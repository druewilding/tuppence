# Sorts payments into categories with the owner's rules. It works everything out afresh each time, so that adding,
# changing or removing a rule leaves things just as if the rules had always been that way.
#
# It only touches payments without a category, and ones that a rule sorted. Anything the owner has sorted is theirs.
class CategorySorter
  Payment = Data.define(:movement_id, :kind, :category_id, :rule_id, :words, :name, :date, :money)

  # Payments that would go to a rule, under the name they have in Tuppence.
  Match = Data.define(:name, :count, :smallest, :largest, :last_on)

  # Leaves out the rule or rules in `without`, and looks at nothing but the movements in `only`, if they're given.
  def initialize(user, without: nil, only: nil)
    @user = user
    @without = without
    @only = only
  end

  def call
    Movement.transaction do
      payments.group_by { |payment| best(payment, rules) }.each { |rule, some| place(some, rule) }
    end
  end

  # What a rule would sort if it were saved as it is now, with the most frequent first.
  def preview(draft)
    others = rules.reject { |rule| rule.id == draft.id }
    payments.select { |payment| best(payment, [*others, draft]).equal?(draft) }
      .group_by { |payment| [payment.name, payment.money.currency] }
      .map { |(name, _), some| match(name, some) }
      .sort_by { |match| [-match.count, match.name] }
  end

  private

  def rules = @rules ||= @user.category_rules.where.not(id: @without).includes(:category).to_a

  def best(payment, rules) = rules.select { |rule| rule.fits?(payment) }.max_by(&:strength)

  def match(name, payments)
    amounts = payments.map { |payment| payment.money.abs }.minmax_by(&:minor_units)
    Match.new(name:, count: payments.size, smallest: amounts.first, largest: amounts.last, last_on: payments.map(&:date).max)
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
      movements.includes(:bank_transactions, entries: :account).map { |movement| describe(movement) }
    end
  end

  def describe(movement)
    Payment.new(movement_id: movement.id, kind: movement.kind, category_id: movement.category.id, rule_id: movement.category_rule_id,
      words: words(movement).unicode_normalize, name: movement.description, date: movement.date, money: movement.money_entries.first.money)
  end

  # What the bank called it, as the owner may have changed that, and shops are recognised by it. PayeeSummary shows the
  # same names, so that a rule made from one of them fits.
  def words(movement)
    row = movement.bank_transactions.first
    return movement.description unless row

    payment = BankPayment.new(row.details, movement.money_entries.first.currency)
    (payment.words unless payment.only_a_number?) || payment.description
  end
end
