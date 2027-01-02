# Payments gathered by who they were to or from, so that they can be sorted a whole shop at a time. It's for AI apps, so
# it hides account numbers, and other people's names too unless they look like a business or the owner lets the app see them.
class PayeeSummary
  # One shop, person or company, in one currency and one direction. Its name is nil if it's hidden. Amounts are positive.
  # `shop_kinds` counts the payments with each code, and `shop_kind` is the most common one.
  Payee = Data.define(:name, :direction, :count, :total, :smallest, :typical, :largest, :first_on, :last_on, :shop_kind, :shop_kinds,
    :accounts, :categories)

  Payment = Data.define(:movement_id, :name, :key, :date, :money, :account, :category, :rule_id, :shop_kind, :own_name, :own_note) do
    def direction = money.positive? ? "in" : "out"
  end

  # What makes two payments the same payee. It can have an account number in it, so it must never leave Tuppence.
  #
  # Shops often come with a branch or receipt number, which differs each time. For anyone else, a number may be all that
  # tells one from another. Without `dates`, the rent for December is to the same payee as the rent for November.
  # `description` is what the movement is called, in case the bank said nothing.
  def self.key(description, bank_payment, dates: true)
    words = (bank_payment&.words || description).downcase
    return words.gsub(/[^[:alnum:]]/, "") if bank_payment&.only_a_number?

    unless bank_payment&.business?
      return dates ? words : BankPayment.without_dates(words).presence || words
    end

    business_key(bank_payment.description) || words
  end

  # What to call a payment, if its name isn't hidden. It's the bank's words rather than the owner's, who may have added who they
  # were with.
  def self.shown_name(description, bank_payment) = HiddenNumbers.hide(bank_payment&.description || description)

  # Without its numbers, or nil if there's nothing else.
  def self.business_key(name)
    HiddenNumbers.hide(name).downcase.gsub(HiddenNumbers::HIDDEN, " ").gsub(/(?<![[:alnum:]])\d{3,}(?![[:alnum:]])/, " ").squish.presence
  end

  # What the owner's rules could still sort, for the owner. One side of a transfer doesn't need a category, but it may be to or
  # from an account that Tuppence can't see.
  def self.unsorted(user, one_sided: false)
    new(user, among: user.movements.merge(Movement.waiting_for_rules(user)), uncategorised_only: !one_sided, show_names: true).payees
  end

  def initialize(user, days: nil.., uncategorised_only: false, show_names: false, show_own_names: false, show_notes: false, among: user.movements)
    @user = user
    @days = days
    @uncategorised_only = uncategorised_only
    @show_names = show_names
    @show_own_names = show_own_names
    @show_notes = show_notes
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
    @known ||= PaymentReader.read(@user, @among).filter_map { |row| PayeeSummary.key(row.description, row.bank_payment) if row.bank_payment&.nobody_private? }.to_set
  end

  # The same as on the To sort page, if it's only those without a category.
  def wanted
    return everything unless @uncategorised_only

    waiting = TransferFinder.waiting_for_other_side(@user).to_set
    everything.select { |payment| payment.category.uncategorised? && !waiting.include?(payment.movement_id) }
  end

  # What the owner calls it, which can say anything, so it's only for an app that they've let see those.
  def own_name(row) = PaymentName.of(row.description, row.bank_payment).own&.then { |name| HiddenNumbers.hide(name) }

  # What the owner wrote about each payment, by its id. Hardly any have one.
  def notes = @notes ||= @show_notes ? @among.where.not(note: nil).pluck(:id, :note).to_h.transform_values { |note| HiddenNumbers.hide_in_lines(note) } : {}

  def everything = @everything ||= PaymentReader.read(@user, @among.where(date: @days).order(:date, :id)).map { |row| describe(row) }

  def describe(row)
    name = PayeeSummary.shown_name(row.description, row.bank_payment)
    Payment.new(movement_id: row.movement_id, name:, key: PayeeSummary.key(row.description, row.bank_payment), date: row.date, money: row.money,
      account: row.account, category: row.category, rule_id: row.rule_id, shop_kind: row.bank_payment&.shop_kind, own_name: (own_name(row) if @show_own_names), own_note: notes[row.movement_id])
  end
end
