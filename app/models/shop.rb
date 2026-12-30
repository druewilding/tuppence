# Everyone the owner has paid: shops, companies and people, each with every payment to and from them in all accounts. It's
# only for the owner, so nobody's name is hidden, unlike in PayeeSummary.
#
# Nothing is saved, so a shop is known by its first payment. Addresses end up in logs, and names don't belong there.
class Shop
  # `key` is what its payments have in common. It can have an account number in it, so it must never leave here.
  Payment = Data.define(:movement, :key, :name, :money) do
    # Money out, or a refund. Income isn't, and nor is money to an account that Tuppence can't see.
    def spending? = movement.category.kind == "spending"

    def paid? = spending? && money.negative?
  end

  attr_reader :id

  # Everyone the owner has paid since then, with the ones paid most often first.
  def self.all(user, days: nil.., among: user.movements)
    described(among).group_by(&:key).values.map { |payments| new(user, payments).during(days) }.select(&:any?)
      .sort_by.with_index { |shop, index| [-shop.count, index] }
  end

  # The one that this payment belongs to, or nil if it wasn't spending.
  def self.of(movement)
    payments = described(movement.user.movements)
    key = payments.find { |payment| payment.movement == movement }&.key
    shop = new(movement.user, payments.select { |payment| payment.key == key })
    shop if shop.any?
  end

  # The newest first. Transfers and starting balances aren't to a shop.
  def self.described(movements)
    businesses = Set.new
    payments = movements.where(kind: %w[spending income]).newest_first.includes(entries: :account, bank_transactions: :account).map do |movement|
      bank_payment = movement.bank_transactions.first&.payment
      # The bank's words rather than the owner's, who may have added who they were with.
      key = PayeeSummary.key(movement, bank_payment, dates: false)
      businesses << key if bank_payment&.business?
      Payment.new(movement:, key:, name: bank_payment&.description || movement.description, money: movement.money_entries.first.money)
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

  def initialize(user, payments, id: payments.map { |payment| payment.movement.id }.min)
    @user = user
    @payments = payments
    @id = id
  end

  # The same shop, with only its payments from these days.
  def during(days) = Shop.new(@user, @payments.select { |payment| days.cover?(payment.movement.date) }, id:)

  def any? = @payments.any?(&:spending?)

  # What it's called most often, or the latest of those.
  def name = @payments.map(&:name).tally.max_by(&:last).first

  def movements = @payments.map(&:movement)

  # The one it's sorted into most often.
  def category = spending.map { |payment| payment.movement.category }.tally.max_by(&:last).first

  # How many times the owner has paid. It's none if there were only refunds.
  def count = paid.size

  def first_on = spending.last.movement.date

  def last_on = spending.first.movement.date

  # What it came to in each currency, minus refunds.
  def spent = in_each_currency(spending) { |amounts| -amounts.reduce(:+) }

  # The amount in the middle, in each currency, as one big payment would make an average misleading.
  def usual = in_each_currency(paid) { |amounts| amounts.map(&:abs).sort_by(&:minor_units)[(amounts.size - 1) / 2] }

  # What came in without being a refund, in each currency.
  def came_in = in_each_currency(@payments.select { |payment| payment.movement.category.kind == "income" && payment.money.positive? }) { |amounts| amounts.reduce(:+) }

  # Month by month, for each currency.
  def histories(showing: Date.current)
    days = CategoryHistory.days(showing)
    sums = spending.select { |payment| days.cover?(payment.movement.date) }
      .group_by { |payment| [payment.money.currency, payment.movement.date.strftime("%Y-%m")] }
      .transform_values { |some| -some.sum { |payment| payment.money.minor_units } }
    CategoryHistory.build(@user, sums, days:)
  end

  private

  def spending = @spending ||= @payments.select(&:spending?)

  def paid = @paid ||= spending.select(&:paid?)

  def in_each_currency(payments) = payments.map(&:money).group_by(&:currency).sort.map { |_, amounts| yield amounts }
end
