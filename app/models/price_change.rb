# A regular payment that costs something else than it used to, such as a phone bill that has gone up. Only a price that was
# paid several times counts as what it used to be, so a bill that's different every time never has one.
class PriceChange
  # How many times in a row it takes for an amount to be a price. Something yearly has too few for that.
  IN_A_ROW = 2
  # How different it has to be. Less than that is only the exchange rate, for something priced in another currency.
  DIFFERENT = 0.01
  # How many times a year each is paid.
  A_YEAR = {"week" => 52, "month" => 12, "quarter" => 4, "year" => 1}.freeze

  attr_reader :regular, :before, :since

  # The ones in one currency from the last year, with the ones that cost the most extra first, and the ones that cost less last.
  def self.all(user, currency:, today: Date.current)
    RegularPayments.new(user, user.accounts.money.active.where(currency:), today:).all
      .select { |regular| regular.to_account.nil? && regular.category&.kind == "spending" }
      .filter_map { |regular| find(regular) }.select { |change| change.since >= today << 12 }
      .sort_by { |change| [-change.extra_a_year.minor_units, change.name] }
  end

  # Nil if the price is the same as ever, or was never the same twice.
  def self.find(regular)
    in_a_row = (regular.rhythm.name == "year") ? 1 : IN_A_ROW
    prices = regular.payments.slice_when { |before, after| before.money != after.money }.to_a
    # Once with something extra on it isn't a new price.
    place = prices[...-1].rindex { |some| some.size >= in_a_row && different?(some.first.money, regular.latest.money) }
    new(regular, before: prices[place].first.money, since: prices[(place + 1)..].flatten.find { |payment| !different?(payment.money, regular.latest.money) }.date) if place
  end

  def self.different?(before, now) = (now - before).abs.minor_units >= before.minor_units * DIFFERENT
  private_class_method :different?

  def initialize(regular, before:, since:)
    @regular, @before, @since = regular, before, since
  end

  delegate :name, :category, to: :regular

  def now = regular.latest.money

  def more? = extra_a_year.positive?

  # If it stays at this price.
  def extra_a_year = (now - before).then { |extra| extra.with(minor_units: extra.minor_units * A_YEAR.fetch(regular.rhythm.name)) }

  # One of its payments, for a link to its shop.
  def movement_id = regular.latest.movement_ids.last
end
