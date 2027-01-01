# An amount in one currency, kept as whole minor units (øre, pence) so nothing is lost to rounding.
Money = Data.define(:minor_units, :currency) do
  def initialize(minor_units:, currency:)
    raise ArgumentError, "minor_units must be a whole number, not #{minor_units.inspect}" unless minor_units.is_a?(Integer)
    raise ArgumentError, "Unknown currency: #{currency.inspect}" unless Money::DECIMAL_PLACES.key?(currency)

    super
  end

  def +(other) = with(minor_units: minor_units + minor_units_of(other))

  def -(other) = with(minor_units: minor_units - minor_units_of(other))

  def -@ = with(minor_units: -minor_units)

  def abs = with(minor_units: minor_units.abs)

  def positive? = minor_units.positive?

  def negative? = minor_units.negative?

  def zero? = minor_units.zero?

  # Such as "£5,249.50" or "5,249.50kr".
  def to_s = "#{"-" if negative?}#{Money.written(abs.digits(delimiter: ","), currency)}"

  # Without the decimals if there aren't any, such as "300kr" but "300.50kr", for where there's little room. Never rounded.
  def to_short_s = to_s.sub(/\.0+(?=\D*\z)/, "")

  # Such as "5249.50", for a form.
  def to_plain_s = digits(delimiter: "")

  protected

  def digits(delimiter:)
    places = Money::DECIMAL_PLACES.fetch(currency)
    whole, part = minor_units.abs.divmod(10**places)
    decimals = ".#{part.to_s.rjust(places, "0")}" if places.positive?

    "#{"-" if minor_units.negative?}#{whole.to_fs(:delimited, delimiter:)}#{decimals}"
  end

  private

  def minor_units_of(other)
    raise ArgumentError, "Can't combine #{currency} with #{other.currency}" unless currency == other.currency

    other.minor_units
  end
end

class Money
  # How many digits come after the decimal point in each currency Tuppence knows. Money.parse relies on it never
  # being three: that's how it knows "1.234" means more than a thousand.
  DECIMAL_PLACES = {
    "AUD" => 2, "CAD" => 2, "CHF" => 2, "CZK" => 2, "DKK" => 2, "EUR" => 2, "GBP" => 2, "HUF" => 2, "INR" => 2,
    "ISK" => 0, "JPY" => 0, "NOK" => 2, "NZD" => 2, "PLN" => 2, "RON" => 2, "SEK" => 2, "USD" => 2, "ZAR" => 2
  }.freeze

  # What goes before and after an amount. Other currencies have their code after it, as "kr" and "$" could be several.
  SYMBOLS = {"GBP" => ["£", ""], "EUR" => ["€", ""], "DKK" => ["", "kr"]}.freeze

  # For a heading, such as "In Danish kroner".
  NAMES = {
    "AUD" => "Australian dollars", "CAD" => "Canadian dollars", "CHF" => "Swiss francs", "CZK" => "Czech koruna",
    "DKK" => "Danish kroner", "EUR" => "euros", "GBP" => "British pounds", "HUF" => "Hungarian forints", "INR" => "Indian rupees",
    "ISK" => "Icelandic krónur", "JPY" => "Japanese yen", "NOK" => "Norwegian kroner", "NZD" => "New Zealand dollars",
    "PLN" => "Polish złoty", "RON" => "Romanian lei", "SEK" => "Swedish kronor", "USD" => "US dollars", "ZAR" => "South African rand"
  }.freeze

  def self.symbols(currency) = SYMBOLS.fetch(currency) { ["", " #{currency}"] }

  # Adds the currency to an amount that's already text.
  def self.written(text, currency) = symbols(currency).then { |before, after| "#{before}#{text}#{after}" }

  # Enough for a house deposit, and small enough that adding lots of them up still fits in the database.
  MOST_DIGITS = 13

  TYPED = /
    \A (?<sign>[-−])?
    (?<whole> \d+ | [1-9]\d{0,2} (?: (?<separator>[.,'’\ ]) \d{3} ) (?: \k<separator> \d{3} )* )
    (?: (?!\k<separator>) [.,] (?<part>\d{1,2}) )? \z
  /x
  private_constant :TYPED

  # Reads an amount as people type it, in English or Danish style: "1,234.50", "1.234,50", "1 234,5" or "1234".
  # Returns nil if it isn't clearly an amount.
  def self.parse(text, currency)
    typed = TYPED.match(text.to_s.gsub(/[[:space:]]+/, " ").strip)
    return unless typed

    places = DECIMAL_PLACES.fetch(currency)
    whole = typed[:whole].gsub(/\D/, "")
    part = typed[:part].to_s
    return if part.length > places || whole.length > MOST_DIGITS

    minor_units = (whole + part.ljust(places, "0")).to_i
    new(minor_units: typed[:sign] ? -minor_units : minor_units, currency:)
  end
end
