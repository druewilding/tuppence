# Payments gathered by who they were to or from, so that they can be sorted a whole shop at a time. It's for AI apps, so
# it hides account numbers, and other people's names too unless they look like a business or the owner lets the app see them.
class PayeeSummary
  # One shop, person or company, in one currency and one direction. Its name is nil if it's hidden. Amounts are positive.
  # `shop_kinds` counts the payments with each code, and `shop_kind` is the most common one.
  Payee = Data.define(:name, :direction, :count, :total, :smallest, :typical, :largest, :first_on, :last_on, :shop_kind, :shop_kinds,
    :accounts, :categories)

  Payment = Data.define(:movement_id, :name, :key, :date, :money, :account, :category, :shop_kind) do
    def direction = money.positive? ? "in" : "out"
  end

  # What makes two payments the same payee. It can have an account number in it, so it must never leave Tuppence.
  #
  # Shops often come with a branch or receipt number, which differs each time. For anyone else, a number may be all that
  # tells one from another. Without `dates`, the rent for December is to the same payee as the rent for November.
  def self.key(movement, bank_payment, dates: true)
    words = (bank_payment&.words || movement.description).downcase
    return words.gsub(/[^[:alnum:]]/, "") if bank_payment&.only_a_number?

    unless bank_payment&.business?
      return dates ? words : BankPayment.without_dates(words).presence || words
    end

    business_key(bank_payment.description) || words
  end

  # Without its numbers, or nil if there's nothing else.
  def self.business_key(name)
    HiddenNumbers.hide(name).downcase.gsub(HiddenNumbers::HIDDEN, " ").gsub(/(?<![[:alnum:]])\d{3,}(?![[:alnum:]])/, " ").squish.presence
  end

  # What the owner's rules could still sort, for the owner. One side of a transfer doesn't need a category, but it may be to or
  # from an account that Tuppence can't see.
  def self.unsorted(user, one_sided: false)
    new(user, among: user.movements.merge(Movement.waiting_for_rules(user)), uncategorised_only: !one_sided, show_names: true).payees
  end

  def initialize(user, days: nil.., uncategorised_only: false, show_names: false, among: user.movements)
    @user = user
    @days = days
    @uncategorised_only = uncategorised_only
    @show_names = show_names
    @among = among
  end

  # The ones with the most payments come first.
  def payees = @payees ||= gather_all(wanted)

  # The same, for only these movements.
  def payees_of(movement_ids) = gather_all(everything.select { |payment| movement_ids.include?(payment.movement_id) })

  # Each one by itself. Those whose name is hidden have none.
  def payments = wanted.map { |payment| showable?(payment.key) ? payment : payment.with(name: nil) }

  # What each movement is called, by its id, leaving out the ones whose name is hidden.
  def names = everything.select { |payment| showable?(payment.key) }.to_h { |payment| [payment.movement_id, payment.name] }

  private

  def gather_all(payments)
    payments.group_by { |payment| [payment.key, payment.direction, payment.money.currency] }
      .sort_by { |key, some| [-some.size, key] }
      .map { |(key, direction, _), some| gather(key, direction, some) }
  end

  def gather(key, direction, payments)
    shop_kinds = payments.filter_map(&:shop_kind).tally
    amounts = payments.map { |payment| payment.money.abs }.sort_by(&:minor_units)
    Payee.new(
      name: name(key, payments), direction:, count: payments.size, total: amounts.reduce(:+),
      smallest: amounts.first, typical: amounts[(amounts.size - 1) / 2], largest: amounts.last,
      first_on: payments.map(&:date).min, last_on: payments.map(&:date).max,
      shop_kind: shop_kinds.max_by(&:last)&.first, shop_kinds:,
      accounts: payments.map(&:account).uniq, categories: payments.map(&:category).tally
    )
  end

  def name(key, payments) = (most_common(payments.map(&:name)) if showable?(key))

  def showable?(key) = @show_names || known.include?(key)

  def most_common(things) = things.tally.max_by(&:last)&.first

  # The keys of everyone that isn't a person. A refund may not say it's from a shop, but it's the same name as when the owner
  # paid there, which could have been before these days.
  def known
    @known ||= BankTransaction.where(movement_id: sortable.select(:id)).includes(:account, :movement)
      .filter_map { |row| PayeeSummary.key(row.movement, row.payment) if row.payment.nobody_private? }.to_set
  end

  # The same as on the To sort page, if it's only those without a category.
  def wanted
    return everything unless @uncategorised_only

    waiting = TransferFinder.waiting_for_other_side(@user).to_set
    everything.select { |payment| payment.category.uncategorised? && !waiting.include?(payment.movement_id) }
  end

  # Transfers and starting balances have no category, so there's nothing to sort.
  def sortable = @among.where(kind: %w[spending income])

  def everything
    @everything ||= begin
      movements = sortable.where(date: @days)
      from_bank = BankTransaction.where(movement_id: movements.select(:id)).includes(:account).index_by(&:movement_id)
      movements.includes(entries: :account).order(:date, :id).map { |movement| describe(movement, from_bank[movement.id]&.payment) }
    end
  end

  def describe(movement, bank_payment)
    # The bank's words rather than the owner's, who may have added who they were with.
    name = HiddenNumbers.hide(bank_payment&.description || movement.description)
    entry = movement.money_entries.first
    Payment.new(movement_id: movement.id, name:, key: PayeeSummary.key(movement, bank_payment), date: movement.date, money: entry.money,
      account: entry.account, category: movement.category, shop_kind: bank_payment&.shop_kind)
  end
end
