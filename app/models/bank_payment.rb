# Makes sense of a transaction as Enable Banking describes it. Which details a bank fills in varies a lot.
class BankPayment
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

  # Payments that haven't settled can still change or disappear.
  def settled? = details["status"] == "BOOK"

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

  def description
    [party, notes.join(" "), details.dig("bank_transaction_code", "description")]
      .filter_map { |words| words.to_s.squish.presence }.first&.truncate(200) || (money.positive? ? "Money in" : "Money out")
  end

  private

  # Who was at the other end.
  def party = details.dig((details["credit_debit_indicator"] == "CRDT") ? "debtor" : "creditor", "name")

  def notes = Array(details["remittance_information"]).compact

  def read_date(text)
    Date.iso8601(text) if text
  rescue Date::Error
    nil
  end
end
