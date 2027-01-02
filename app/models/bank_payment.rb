# Makes sense of a transaction as Enable Banking describes it, which NatwestFile and Monzo do too. Which details a bank fills in varies a lot.
class BankPayment
  # How many digits before it's worth hiding most of them.
  LONG_NUMBER = 8
  # How many there are in an account number, with the bank's part in front, in Denmark and the UK.
  ACCOUNT_NUMBER = 11..14

  # Kinds of card payment that are often to a person, such as through a payment app: sending money, and topping up.
  MAYBE_A_PERSON = ["4829", "6012", "6051", *"6532".."6540"].freeze
  COMPANY = %r{\s(a/s|aps|ltd|limited|plc|gmbh|llc|inc)\.?\z}i

  # Card readers and payment apps put themselves in front of whoever was paid, which is often one person.
  PAID_THROUGH = /\A(i?zettle|iz(?=\s*\*)|pp(?=\s*\*)|sum\s?up|sq|square|stripe|mobile\s?pay|vipps|swish|paypal|revolut|wise|venmo|cash app|monzo)(?![[:alnum:]])/i

  # What NatWest's files call card payments and direct debits. They don't say what kind of shop it was.
  NATWEST_CARD = "POS"
  NATWEST_DIRECT_DEBIT = "D/D"
  # How Monzo says the same. Money that leaves through Bacs is always a direct debit.
  MONZO_CARD = "mastercard"
  MONZO_BACS = "bacs"

  MONTHS = /(?<![[:alpha:]])(januar[iy]?|februar[iy]?|mars|marts|march|märz|april|maj|mai|may|jun[ei]|jul[iy]|augusti?|september|o[ck]tober|november|de[cs]ember|dezember)(?![[:alpha:]])/i
  MONTH_OR_NAME = /\A(april|may|maj|mai|june|juni|juli)\z/i
  # What people pay for by the month, right before the month's name.
  MONTHLY = /(?<![[:alpha:]])(rent|[[:alpha:]]*leje|husleie|hyra|miete|salary|wages|løn|allowance|pocket money|lommepenge|invoice|faktura|bills|regning|fees?|subs|subscription|abonnement|kontingent|membership|medlemskab)([[:punct:][:space:]]+(for|til|i|of))?[[:punct:][:space:]]+\z/i
  # A day or a year beside a month's name.
  DAY_OR_YEAR = /(\d{1,2}|20\d\d)/
  DAY_BEFORE = /(?<![[:alnum:]])#{DAY_OR_YEAR}[\s.\/-]*\z/
  DAY_AFTER = /\A[\s.\/-]*#{DAY_OR_YEAR}(?![[:alnum:]])/
  # Some of these are names too, so they're only months beside a number.
  SHORT_MONTH = /jan|feb|mar|apr|jun|jul|aug|sept?|o[ck]t|nov|de[csz]/i
  SHORT_DATE = /(?<![[:alnum:]])(\d+[\s.\/-]*#{SHORT_MONTH}|#{SHORT_MONTH}[\s.\/-]*\d+)(?![[:alnum:]])/i
  # Such as 2026-12-30, 30/12/2026, 30.12 or only the year.
  FULL_DATE = %r{(?<![[:alnum:]./-])(20\d\d([./-]\d{1,2}){0,2}|\d{1,2}[./-]\d{1,2}([./-](20)?\d\d)?|\d{1,2}[./-]20\d\d)(?![[:alnum:]/-]|\.\d)}
  # Any word with a digit in it, such as 2026 or A1B2-C3.
  NUMBERED = /(?<![[:alnum:]-])(?=[[:alnum:]-]*\d)[[:alnum:]-]+/

  # What #without_number calls something that only has a long number.
  ENDING = /\A(to|from) (account|number) ending [[:alnum:]]{4}\z/i

  attr_reader :details

  def initialize(details, currency)
    @details = details
    @currency = currency
  end

  # Reads an amount such as "1234.5". Returns nil unless it's exact.
  def self.money(amount, currency)
    return unless amount.is_a?(Hash) && amount["currency"] == currency

    minor_units = BigDecimal(amount["amount"].to_s) * 10**Money::DECIMAL_PLACES.fetch(currency)
    Money.new(minor_units: minor_units.to_i, currency:) if minor_units.frac.zero?
  rescue ArgumentError
    nil
  end

  # Takes out the dates and months, but leaves other numbers, as those may say who it was to.
  def self.without_dates(text)
    # Kim April and Kim June are two people, but "Rent April" and "Rent June" aren't two landlords. The months come first,
    # while the numbers beside them are still there.
    rest = text.gsub(MONTHS) { |month| maybe_a_name?(month, $~.pre_match, $~.post_match) ? month : " " }
    rest = [SHORT_DATE, FULL_DATE].reduce(rest) { |some, pattern| some.gsub(pattern, " ") }
    rest.gsub(/(?<![[:alnum:]])[[:punct:]]+(?![[:alnum:]])/, " ").squish
  end

  def self.maybe_a_name?(month, before, after)
    month.match?(MONTH_OR_NAME) && !before.match?(MONTHLY) && !before.match?(DAY_BEFORE) && !after.match?(DAY_AFTER)
  end
  private_class_method :maybe_a_name?

  # Text from a bank without any dates and references, as they're different each time. If that's all there is, it stays. The end of an
  # account number says which account it is, so that stays too.
  def self.kind_of(text)
    (text.match?(ENDING) ? text : without_references(text).presence || text).downcase
  end

  def self.without_references(text)
    [SHORT_DATE, NUMBERED, MONTHS].reduce(text) { |rest, pattern| rest.gsub(pattern, " ") }.gsub(/(?<![[:alnum:]])[[:punct:]]+(?![[:alnum:]])/, " ").squish
  end
  private_class_method :without_references

  def self.only_references?(text) = without_references(text).empty?

  # Payments that haven't settled can still change or disappear.
  def settled? = details["status"] == "BOOK"

  # Whether it only counts as settled because it's so old. Until Monzo says it has settled, it can still change or disappear.
  def only_old? = !!details.dig("monzo", "only_old")

  def readable? = !!(date && money)

  # When it reached the account, like on a statement.
  def date
    @date ||= %w[booking_date value_date transaction_date].lazy.filter_map { |field| read_date(details[field]) }.first
  end

  # Negative if it left the account. The bank says which way it went separately from the amount.
  def money
    amount = self.class.money(details["transaction_amount"], @currency)&.abs
    case details["credit_debit_indicator"]
    when "CRDT" then amount
    when "DBIT" then amount && -amount
    end
  end

  def reference = details["entry_reference"].presence

  # Everything it says, for telling payments apart.
  def text = [party, *notes].join(" ").downcase.squish

  def description = without_number(words) || words&.truncate(200) || (money.positive? ? "Money in" : "Money out")

  # The most useful thing the bank says about it, as it was.
  def words
    [party, notes.join(" "), details.dig("bank_transaction_code", "description")].filter_map { |text| text.to_s.squish.presence }.first
  end

  # What kind of shop it was, as a four-digit merchant category code (ISO 18245). Only card payments have one.
  def shop_kind = details["merchant_category_code"].to_s[/\A\d{4}\z/]

  # Whether it was a card payment at a shop, rather than to a person or an account.
  def shop?
    return !MAYBE_A_PERSON.include?(shop_kind) if shop_kind

    (natwest_type == NATWEST_CARD || monzo_scheme == MONZO_CARD) && !paid_through?
  end

  # Its words without any dates and references, so that regular payments say the same each time. If that's all there is,
  # they stay.
  def kind_of_words
    BankPayment.kind_of((only_a_number? || BankPayment.only_references?(words.to_s)) ? description : words)
  end

  # Whether the bank only gave a number, so the description is the end of it.
  def only_a_number? = !!without_number(words)

  # Whether it looks like a business was at the other end. When there's any doubt, it says no. It can't tell if someone
  # who works for themselves takes cards under their own name.
  def business?
    name = party.to_s.squish
    return false if name.empty?

    # Only organisations can collect direct debits.
    name.match?(COMPANY) || ((shop? || direct_debit?) && !paid_through?)
  end

  # Whether the description doesn't name a person: it's a business, the end of a number, or Tuppence's own words.
  def nobody_private? = business? || only_a_number? || words.blank?

  private

  def natwest_type = details.dig("natwest", "type")

  def monzo_scheme = details.dig("monzo", "scheme")

  def direct_debit? = natwest_type == NATWEST_DIRECT_DEBIT || (monzo_scheme.to_s.start_with?(MONZO_BACS) && details["credit_debit_indicator"] == "DBIT")

  def paid_through? = party.to_s.squish.match?(PAID_THROUGH)

  # Who was at the other end.
  def party = details.dig((details["credit_debit_indicator"] == "CRDT") ? "debtor" : "creditor", "name")

  # A name to use when the bank only gives a long number, such as "From account ending 6789". Descriptions are for
  # showing around, and full account numbers aren't.
  def without_number(text)
    number = text.to_s.gsub(%r{[\s./-]}, "")
    digits = number.count("0-9")
    return unless digits >= LONG_NUMBER && number.match?(/\A([A-Z]{2}\d{2}[A-Z0-9]+|\d+)\z/)

    account = number.match?(/\A[A-Z]/) || ACCOUNT_NUMBER.cover?(digits)
    "#{money.positive? ? "From" : "To"} #{account ? "account" : "number"} ending #{number.last(4)}"
  end

  def notes = Array(details["remittance_information"]).compact

  def read_date(text)
    Date.iso8601(text) if text
  rescue Date::Error
    nil
  end
end
