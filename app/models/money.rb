# An amount in one currency, kept as whole minor units (øre, pence) so nothing is lost to rounding.
Money = Data.define(:minor_units, :currency) do
  def initialize(minor_units:, currency:)
    raise ArgumentError, "minor_units must be a whole number, not #{minor_units.inspect}" unless minor_units.is_a?(Integer)
    raise ArgumentError, "Unknown currency: #{currency.inspect}" unless Money::DECIMAL_PLACES.key?(currency)

    super
  end

  def +(other) = with(minor_units: minor_units + minor_units_of(other))

  def -(other) = with(minor_units: minor_units - minor_units_of(other))

  # Such as "5,249.50 DKK".
  def to_s
    places = Money::DECIMAL_PLACES.fetch(currency)
    whole, part = minor_units.abs.divmod(10**places)
    sign = "-" if minor_units.negative?

    "#{sign}#{whole.to_fs(:delimited)}.#{part.to_s.rjust(places, "0")} #{currency}"
  end

  private

  def minor_units_of(other)
    raise ArgumentError, "Can't combine #{currency} with #{other.currency}" unless currency == other.currency

    other.minor_units
  end
end

class Money
  # How many digits come after the decimal point in each currency Tuppence knows.
  DECIMAL_PLACES = {"DKK" => 2, "GBP" => 2}.freeze
end
