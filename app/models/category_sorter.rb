# Sorts payments into categories with the owner's rules. It works everything out afresh each time, so that adding,
# changing or removing a rule leaves things just as if the rules had always been that way.
#
# It only touches payments without a category, and ones that a rule sorted. Anything the owner has sorted is theirs.
class CategorySorter
  Payment = Data.define(:movement_id, :kind, :category_id, :rule_id, :words, :shop_type, :name, :date, :money)

  # Payments that would go to a rule, under the name they have in Tuppence. `kind` says if they're money out or in.
  Match = Data.define(:name, :kind, :count, :smallest, :largest, :last_on)

  # Leaves out the rule or rules in `without`, and looks at nothing but the movements in `only`, if they're given.
  #
  # With `names`, from PayeeSummary#names, it goes by those and leaves out payments without one. That's for telling an app
  # what rules fit, as it could guess its way to a hidden name otherwise. Never sort with it.
  def initialize(user, without: nil, only: nil, names: nil)
    @user = user
    @without = without
    @only = only
    @names = names
  end

  def call
    Movement.transaction do
      payments.group_by { |payment| best(payment, rules) }.each { |rule, some| place(some, rule) }
    end
  end

  # The ids of the movements that go to each rule, by the rule's id. It changes nothing.
  def tally
    payments.group_by { |payment| best(payment, rules)&.id }.transform_values { |some| some.map(&:movement_id) }.tap { |found| found.default = [].freeze }
  end

  # What a rule would sort if it were saved as it is now, with the most frequent first.
  def preview(draft)
    with_draft = [*rules.reject { |rule| rule.id == draft.id }, draft]
    payments.select { |payment| best(payment, with_draft).equal?(draft) }
      .group_by { |payment| [payment.name, payment.kind, payment.money.currency] }
      .map { |(name, kind, _), some| match(name, kind, some) }
      .sort_by { |match| [-match.count, match.name, match.kind] }
  end

  private

  def rules = @rules ||= @user.category_rules.where.not(id: @without).includes(:category).to_a

  def best(payment, rules) = by_name(payment, rules).select { |rule| rule.fits_money?(payment) }.max_by { |rule| rule.strength(payment.kind) }

  # Most payments have the same name as many others, so each name only has to be compared with the rules once. Otherwise,
  # years of payments and a few hundred rules would take too long for a page.
  def by_name(payment, rules)
    @by_name ||= {}.compare_by_identity
    names = @by_name[rules] ||= {}
    names[[payment.words, payment.shop_type]] ||= begin
      for_types, for_words = (@by_kind ||= {}.compare_by_identity)[rules] ||= rules.partition(&:for_shop_type?)
      [*(names[payment.words] ||= with_words(payment.words, for_words)), *for_types.select { |rule| rule.fits_name?(nil, payment.shop_type) }]
    end
  end

  # Each rule's pattern is only looked up once, as there can be hundreds of thousands of these.
  def with_words(words, rules)
    patterns = (@patterns ||= {}.compare_by_identity)[rules] ||= rules.map { |rule| [rule, rule.pattern] }
    patterns.filter_map { |rule, pattern| rule if words.match?(pattern) }
  end

  def match(name, kind, payments)
    amounts = payments.map { |payment| payment.money.abs }.minmax_by(&:minor_units)
    Match.new(name:, kind:, count: payments.size, smallest: amounts.first, largest: amounts.last, last_on: payments.map(&:date).max)
  end

  # Only the ledger's side changes, and by the same amounts, so this doesn't need to go through each movement.
  def place(payments, rule)
    payments.group_by(&:kind).each do |kind, some|
      category_id = rule&.category_id || @user.ledger_account(kind).id
      moving = some.reject { |payment| payment.category_id == category_id && payment.rule_id == rule&.id }
      moving.group_by(&:category_id).each do |from, group|
        Entry.where(movement_id: group.map(&:movement_id), account_id: from).update_all(account_id: category_id)
      end
      Movement.where(id: moving.map(&:movement_id)).update_all(category_rule_id: rule&.id, updated_at: Time.current)
    end
  end

  def payments
    @payments ||= begin
      movements = @user.movements.merge(Movement.waiting_for_rules(@user).or(Movement.where.not(category_rule_id: nil)))
      movements = movements.where(id: @only) if @only
      movements = movements.where(id: @names.keys) if @names
      PaymentReader.read(@user, movements).map { |row| describe(row) }
    end
  end

  def describe(row)
    Payment.new(movement_id: row.movement_id, kind: row.kind, category_id: row.category.id, rule_id: row.rule_id,
      words: (@names ? @names.fetch(row.movement_id) : words(row.description, row.bank_payment)).unicode_normalize,
      shop_type: ShopType.for_code(row.bank_payment&.shop_kind)&.key, name: PaymentName.of(row.description, row.bank_payment).to_s, date: row.date, money: row.money)
  end

  # What the bank called it, as the owner may have changed that, and shops are recognised by it. PayeeSummary shows the
  # same names, so that a rule made from one of them fits.
  def words(description, payment)
    return description unless payment

    (payment.words unless payment.only_a_number?) || payment.description
  end
end
