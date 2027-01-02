# Everyone the owner has paid: shops, companies and people, each with every payment to and from them in all accounts. It's
# only for the owner, so nobody's name is hidden, unlike in PayeeSummary.
#
# A bank can say the same about several shops, such as anything paid through PayPal. So payments that the owner has named belong to a shop
# with that name, along with any that the bank calls that, instead of the one the bank says.
#
# Nothing is saved, so a shop is known by its first payment. Addresses end up in logs, and names don't belong there.
class Shop
  # `key` is what its payments have in common. It can have an account number in it, so it must never leave here. `bank_key` is the same
  # without the owner's name for it, and `bank_name` is what the bank says, if they've named it.
  Payment = Data.define(:movement_id, :date, :category, :key, :name, :money, :bank_key, :bank_name) do
    def initialize(key:, bank_key: key, bank_name: nil, **) = super

    # Money out, or a refund. Income isn't, and nor is money to an account that Tuppence can't see.
    def spending? = category.kind == "spending"

    def paid? = spending? && money.negative?
  end

  # `named` has the shops that the owner made by naming payments that would be in this one. Only `of` looks for them.
  attr_reader :id, :named

  # Everyone the owner has paid since then, with the ones paid most often first.
  def self.all(user, days: nil.., among: user.movements)
    described(user, among).group_by(&:key).values.map { |payments| new(user, payments).during(days) }.select(&:any?)
      .sort_by.with_index { |shop, index| [-shop.count, index] }
  end

  # The one that this payment belongs to, or nil if it wasn't spending.
  def self.of(movement)
    payments = described(movement.user, movement.user.movements)
    key = payments.find { |payment| payment.movement_id == movement.id }&.key
    named = payments.select { |payment| payment.bank_key == key && payment.key != key }.map(&:key).uniq
    shops = payments.group_by(&:key).slice(*named).values.map { |some| new(movement.user, some) }.select(&:any?).sort_by { |some| some.name.downcase }
    shop = new(movement.user, payments.select { |payment| payment.key == key }, named: shops)
    shop if shop.any?
  end

  # The newest first. Transfers and starting balances aren't to a shop.
  def self.described(user, movements)
    businesses = Set.new
    own = {}
    payments = PaymentReader.read(user, movements.newest_first).map do |row|
      bank_payment = row.bank_payment
      key = PayeeSummary.key(row.description, bank_payment, dates: false)
      businesses << key if bank_payment&.business?
      own[row.movement_id] = PaymentName.of(row.description, bank_payment).own
      Payment.new(movement_id: row.movement_id, date: row.date, category: row.category, key:, name: bank_payment&.description || row.description, money: row.money)
    end
    payments.map { |payment| with_own_name(with_its_shop(payment, businesses), own[payment.movement_id], businesses) }
  end
  private_class_method :described

  # A refund may not say it's from a shop, so its branch or receipt number is still there. Without it, it could be from one
  # that the owner has paid.
  def self.with_its_shop(payment, businesses)
    return payment if payment.money.negative? || businesses.include?(payment.key)

    key = PayeeSummary.business_key(payment.name)
    businesses.include?(key) ? payment.with(key:, bank_key: key) : payment
  end
  private_class_method :with_its_shop

  def self.with_own_name(payment, name, businesses)
    return payment unless name

    key = PayeeSummary.business_key(name)
    payment.with(key: businesses.include?(key) ? key : name.downcase, name:, bank_name: payment.name)
  end
  private_class_method :with_own_name

  def initialize(user, payments, id: payments.map(&:movement_id).min, named: [])
    @user = user
    @payments = payments
    @id = id
    @named = named
  end

  # The same shop, with only its payments from these days.
  def during(days) = Shop.new(@user, @payments.select { |payment| days.cover?(payment.date) }, id:, named:)

  def any? = @payments.any?(&:spending?)

  # What it's called most often, or the latest of those.
  def name = @payments.map(&:name).tally.max_by(&:last).first

  # What the bank calls the payments that the owner named, which can be several things.
  def bank_names = @payments.filter_map(&:bank_name).uniq(&:downcase)

  # What finds it in a search: what the bank says if the owner named it, and its name, in the order that a payment has them too.
  def words = [*bank_names, name].join(" ")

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
