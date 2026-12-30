# What the owner paid for money in another currency, fees included: what left one account, over what arrived in another.
# It's only ever worked out from two amounts that are known, never the other way round.
class ExchangePrice
  # Very roughly what one of each is worth in DKK. It's only for telling that two amounts can't be the same money, such as
  # a salary and a small bill, or which of two incomes is the bigger, so it hardly matters when it's out of date. Never show it, or convert anything with it.
  ROUGH_WORTH = {
    "AUD" => 4.5, "CAD" => 4.8, "CHF" => 7.9, "CZK" => 0.3, "DKK" => 1.0, "EUR" => 7.46, "GBP" => 8.7, "HUF" => 0.019, "INR" => 0.078,
    "ISK" => 0.053, "JPY" => 0.045, "NOK" => 0.64, "NZD" => 4.0, "PLN" => 1.75, "RON" => 1.5, "SEK" => 0.66, "USD" => 6.6, "ZAR" => 0.37
  }.freeze
  # How many times more or less than that it can be.
  ROUGHLY = 1.4
  # How far apart prices can be, as fees and exchange rates change.
  SIMILAR = 1.1

  # Only for telling which of two amounts is likely to be bigger.
  def self.rough_worth(money) = money.minor_units * ROUGH_WORTH.fetch(money.currency) / 10**Money::DECIMAL_PLACES.fetch(money.currency)

  # The middle one.
  def self.usual(prices) = prices.sort_by(&:value)[prices.size / 2]

  # Such as "8.50 to 9.00kr for each £1". They need to be between the same currencies.
  def self.range(prices)
    amounts = prices.sort_by { |price| price.amount.to_d }.map(&:amount).values_at(0, -1).uniq
    prices.first.to_s.sub(prices.first.amount, amounts.join(" to "))
  end

  attr_reader :leaving, :arriving

  # Neither amount can be zero.
  def initialize(leaving, arriving)
    @leaving, @arriving = leaving.abs, arriving.abs
  end

  # How much left for each one that arrived.
  def value = @value ||= whole(leaving) / whole(arriving)

  # Whether the two amounts could be the same money at all.
  def possible? = within?(value, ROUGH_WORTH.fetch(arriving.currency) / ROUGH_WORTH.fetch(leaving.currency), ROUGHLY)

  # For two between the same currencies.
  def similar?(other) = within?(value, other.value, SIMILAR)

  # How far apart two prices are, where 0.01 is about one per cent.
  def apart(other) = Math.log(value / other.value).abs

  # Such as "8.75kr for each £1". The currency that's worth less always comes first, so that prices can be compared.
  def to_s
    less, more = [leaving.currency, arriving.currency].sort_by { |currency| ROUGH_WORTH.fetch(currency) }
    "#{Money.written(amount, less)} for each #{Money.written("1", more)}"
  end

  # Only the number, such as "8.75".
  def amount = format("%.2f", (ROUGH_WORTH.fetch(leaving.currency) < ROUGH_WORTH.fetch(arriving.currency)) ? value : 1 / value)

  private

  def whole(money) = Rational(money.minor_units, 10**Money::DECIMAL_PLACES.fetch(money.currency))

  def within?(one, other, times) = one <= other * times && one * times >= other
end
