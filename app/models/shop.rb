# Everyone the owner has paid: shops, companies and people, each with every payment to and from them in all accounts. It's
# only for the owner, so nobody's name is hidden, unlike in PayeeSummary.
#
# Nothing is saved, so a shop is known by its first payment. Addresses end up in logs, and names don't belong there.
class Shop
  # `key` is what its payments have in common. It can have an account number in it, so it must never leave here. `own_name` is the owner's
  # name for it, if they've given it one.
  Payment = Data.define(:movement_id, :date, :category, :key, :name, :own_name, :money) do
    # Money out, or a refund. Income isn't, and nor is money to an account that Tuppence can't see.
    def spending? = category.kind == "spending"

    def paid? = spending? && money.negative?
  end

  attr_reader :id

  # Everyone the owner has paid since then, with the ones paid most often first.
  def self.all(user, days: nil.., among: user.movements)
    described(user, among).group_by(&:key).values.map { |payments| new(user, payments).during(days) }.select(&:any?)
      .sort_by.with_index { |shop, index| [-shop.count, index] }
  end

  # The one that this payment belongs to, or nil if it wasn't spending.
  def self.of(movement)
    payments = described(movement.user, movement.user.movements)
    key = payments.find { |payment| payment.movement_id == movement.id }&.key
    shop = new(movement.user, payments.select { |payment| payment.key == key })
    shop if shop.any?
  end

  # The newest first. Transfers and starting balances aren't to a shop.
  def self.described(user, movements)
    businesses = Set.new
    payments = PaymentReader.read(user, movements.newest_first).map do |row|
      bank_payment = row.bank_payment
      # The bank's words rather than the owner's, who may have added who they were with.
      key = PayeeSummary.key(row.description, bank_payment, dates: false)
      businesses << key if bank_payment&.business?
      Payment.new(movement_id: row.movement_id, date: row.date, category: row.category, key:, name: bank_payment&.description || row.description,
        own_name: PaymentName.of(row.description, bank_payment).own, money: row.money)
    end
    payments.map { |payment| with_its_shop(payment, businesses) }
  end
  private_class_method :described

  # A refund may not say it's from a shop, so its branch or receipt number is still there. Without it, it could be from one
  # that the owner has paid.
  def self.with_its_shop(payment, businesses)
    return payment if payment.money.negative? || businesses.include?(payment.key)

    key = PayeeSummary.business_key(payment.name)
    businesses.include?(key) ? payment.with(key:) : payment
  end
  private_class_method :with_its_shop

  def initialize(user, payments, id: payments.map(&:movement_id).min)
    @user = user
    @payments = payments
    @id = id
  end

  # The same shop, with only its payments from these days.
  def during(days) = Shop.new(@user, @payments.select { |payment| days.cover?(payment.date) }, id:)

  def any? = @payments.any?(&:spending?)

  # What it's called most often, or the latest of those.
  def name = @payments.map(&:name).tally.max_by(&:last).first

  # What the owner calls some of its payments, as a bank can say the same about several shops, such as anything paid through PayPal.
  def own_names = @payments.filter_map(&:own_name).uniq(&:downcase).sort_by(&:downcase)

  # With the newest first, like the payments.
  def movement_ids = @payments.map(&:movement_id)

  def movements = @user.movements.where(id: movement_ids).newest_first.includes(entries: :account, bank_transactions: :account)

  # The one it's sorted into most often.
  def category = spending.map { |payment| payment.category }.tally.max_by(&:last).first

  # How many times the owner has paid. It's none if there were only refunds.
  def count = paid.size

  def first_on = spending.last.date

  def last_on = spending.first.date

  # What it came to in each currency, minus refunds.
  def spent = in_each_currency(spending) { |amounts| -amounts.reduce(:+) }

  # The amount in the middle, in each currency, as one big payment would make an average misleading.
  def usual = in_each_currency(paid) { |amounts| amounts.map(&:abs).sort_by(&:minor_units)[(amounts.size - 1) / 2] }

  # What came in without being a refund, in each currency.
  def came_in = in_each_currency(@payments.select { |payment| payment.category.kind == "income" && payment.money.positive? }) { |amounts| amounts.reduce(:+) }

  # Month by month, for each currency.
  def histories(showing: Date.current)
    days = CategoryHistory.days(showing)
    sums = spending.select { |payment| days.cover?(payment.date) }
      .group_by { |payment| [payment.money.currency, payment.date.strftime("%Y-%m")] }
      .transform_values { |some| -some.sum { |payment| payment.money.minor_units } }
    CategoryHistory.build(@user, sums, days:)
  end

  private

  def spending = @spending ||= @payments.select(&:spending?)

  def paid = @paid ||= spending.select(&:paid?)

  def in_each_currency(payments) = payments.map(&:money).group_by(&:currency).sort_by { |currency, _| @user.currency_order(currency) }.map { |_, amounts| yield amounts }
end
