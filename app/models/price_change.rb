# A regular payment that costs something else than it used to, such as a phone bill that has gone up. Both prices
# have to be paid several times to be sure, so a bill that's different every time never has one. One that was always the same
# until the latest time may have a new price, or only something extra on it once.
class PriceChange
  # How many times in a row it takes for an amount to be a price. Something yearly has too few for that.
  IN_A_ROW = 2
  # How many times in a row it has to cost the same for the very next one to stand out.
  STEADY = 3
  # How different it has to be. Less than that is only the exchange rate, for something priced in another currency.
  DIFFERENT = 0.01
  # How many days a new price is news for, once it's been paid often enough to be one.
  NEWS = 14
  # How many times each is paid per year.
  PER_YEAR = {"week" => 52, "month" => 12, "quarter" => 4, "year" => 1}.freeze

  # `since` is the first day it was paid, and `sure_since` the day it had been paid often enough to be a price,
  # or nil if it hasn't yet.
  attr_reader :regular, :before, :since, :sure_since

  # The ones in one currency from the last year, with the ones that cost the most extra first, and the ones that cost less last.
  # The ones that it isn't sure of come after those.
  def self.all(user, currency:, today: Date.current)
    RegularPayments.new(user, user.accounts.money.active.where(currency:), today:).all
      .select { |regular| regular.to_account.nil? && regular.category&.kind == "spending" }
      .filter_map { |regular| find(regular) }.select { |change| change.since >= today << 12 }
      .sort_by { |change| [change.sure? ? 0 : 1, -change.extra_per_year.minor_units, change.name] }
  end

  # Nil if the price is the same as ever, or was never the same twice.
  def self.find(regular)
    in_a_row = (regular.rhythm.name == "year") ? 1 : IN_A_ROW
    prices = regular.payments.slice_when { |before, after| before.money != after.money }.to_a
    place = prices[...-1].rindex { |some| some.size >= in_a_row && different?(some.first.money, regular.latest.money) }
    return unless place

    at_this_price = prices[(place + 1)..].flatten.reject { |payment| different?(payment.money, regular.latest.money) }
    sure_since = at_this_price[in_a_row - 1]&.date
    return unless sure_since || stands_out?(regular, prices, place)

    new(regular, before: prices[place].first.money, since: at_this_price.first.date, sure_since:)
  end

  # Whether the latest one comes right after enough that were all the same. Something weekly is soon paid again, so that can wait.
  def self.stands_out?(regular, prices, place)
    regular.rhythm.months && place == prices.size - 2 && prices[place].size >= STEADY && same_bill?(regular, prices[place].last)
  end
  private_class_method :stands_out?

  # Whether the latest one could be the bill itself. Something else from the same shop comes too soon after the one before, or on the
  # same day as the bill, when they count as one payment.
  def self.same_bill?(regular, before)
    regular.latest.date - before.date >= regular.rhythm.days.first && regular.latest.movement_ids.size == before.movement_ids.size
  end
  private_class_method :same_bill?

  def self.different?(before, now) = (now - before).abs.minor_units >= before.minor_units * DIFFERENT
  private_class_method :different?

  def initialize(regular, before:, since:, sure_since:)
    @regular, @before, @since, @sure_since = regular, before, since, sure_since
  end

  delegate :name, :category, to: :regular

  def now = regular.latest.money

  def sure? = !sure_since.nil?

  # It's news when it may be a new price, and again once that's sure.
  def news?(today = Date.current) = (sure_since || since) > today - NEWS

  def more? = extra_per_year.positive?

  # If it stays at this price.
  def extra_per_year = (now - before).then { |extra| extra.with(minor_units: extra.minor_units * PER_YEAR.fetch(regular.rhythm.name)) }

  # One of its payments, for a link to its shop.
  def movement_id = regular.latest.movement_ids.last
end
