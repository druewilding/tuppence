require "csv"

# Reads the CSV file that NatWest gives when you download your payments. It has a row for each payment, with the account's
# balance after it. Payments come out as Enable Banking would describe them, so that BankPayment understands both.
class NatwestFile
  # Its message is for the owner. It says which row was the problem, but never what's in it.
  class Unreadable < StandardError; end

  # A place where the balance doesn't follow on from the one before: by how much, and between which days.
  Gap = Data.define(:after, :before, :money)

  CURRENCY = "GBP"
  COLUMNS = ["date", "type", "description", "value", "balance", "account number"].freeze
  MOST_BYTES = 5.megabytes
  MOST_PAYMENTS = 20_000

  # What to call a payment that has no description.
  TYPES = {
    "BAC" => "Automated credit", "BGC" => "Bank giro credit", "C/L" => "Cash machine", "CHG" => "Charge", "CHQ" => "Cheque",
    "D/D" => "Direct debit", "DPC" => "Online payment", "INT" => "Interest", "POS" => "Card payment", "S/O" => "Standing order",
    "TFR" => "Transfer"
  }.freeze
  # NatWest doesn't say what kind of shop a card payment was to, but this type is always a cash machine.
  SHOP_KINDS = {"C/L" => "6011"}.freeze

  # Card payments start with the end of the card's number and the day, such as "1234 05MAR26 C".
  CARD = /\A(?<card>\d{4} \d{2}[A-Z]{3}\d{2}(?: [A-Z]{1,2}(?=\z))?)(?: (?<rest>.+))?\z/

  # An account number, with or without its sort code, or anything else as long as one.
  LONG_NUMBER = /\d(?:[ -]?\d){7,}/

  DATES = {%r{\A\d{1,2}/\d{1,2}/\d{4}\z} => "%d/%m/%Y", /\A\d{1,2} [a-z]{3} \d{4}\z/i => "%d %b %Y", /\A\d{4}-\d{2}-\d{2}\z/ => "%Y-%m-%d"}.freeze

  Row = Data.define(:date, :money, :balance, :details)

  attr_reader :account_number

  def initialize(contents)
    raise Unreadable, "That file is too big." if contents.bytesize > MOST_BYTES

    lines = read_lines(as_text(contents))
    @rows = in_order(lines.map { |number, cells| read_row(number, cells) })
    numbers = lines.map { |_, cells| cells["account number"].gsub(/\D/, "") }.uniq
    raise Unreadable, "That file doesn't say which account it's for." if numbers.include?("")
    raise Unreadable, "That file has more than one account in it. Download one account at a time, and give me each file." if numbers.many?

    @account_number = numbers.sole
  end

  # From the oldest to the newest.
  def payments = @rows.map(&:details)

  def first_on = @rows.first.date

  def last_on = @rows.last.date

  # What was in the account before the first payment, and after the last one.
  def opening = @rows.first.balance - @rows.first.money

  def closing = @rows.last.balance

  def gaps = gaps_in(@rows)

  private

  # Older downloads aren't always in UTF-8.
  def as_text(contents)
    text = contents.dup.force_encoding(Encoding::UTF_8)
    text = contents.dup.force_encoding(Encoding::Windows_1252).encode(Encoding::UTF_8, invalid: :replace, undef: :replace) unless text.valid_encoding?
    text.delete_prefix("\uFEFF")
  end

  # Each payment's cells by the name of their column, with where it is in the file.
  def read_lines(text)
    header = nil
    lines = []
    CSV.new(text, liberal_parsing: true, skip_blanks: true).each.with_index(1) do |cells, number|
      # Spreadsheets need an apostrophe in front of some things, so NatWest adds one.
      cells = cells.map { |cell| cell.to_s.squish.delete_prefix("'") }
      if header
        lines << [number, Hash.new("").merge(header.zip(cells).to_h.compact)] if cells.any?(&:present?)
      elsif (COLUMNS - cells.map(&:downcase)).empty?
        header = cells.map(&:downcase)
      end
      raise Unreadable, "That file has too many payments in it. Try a shorter time." if lines.size > MOST_PAYMENTS
    end
    raise Unreadable, "That doesn't look like a CSV file from NatWest. It needs columns called Date, Type, Description, Value, Balance and Account Number." unless header
    raise Unreadable, "There are no payments in that file." if lines.empty?

    lines
  rescue CSV::MalformedCSVError
    raise Unreadable, "That doesn't look like a CSV file from NatWest."
  end

  def read_row(number, cells)
    date = read_date(cells["date"]) || raise(Unreadable, "I can't read the date in row #{number}, so I haven't kept anything.")
    money = Money.parse(cells["value"], CURRENCY) || raise(Unreadable, "I can't read the value in row #{number}, so I haven't kept anything.")
    raise Unreadable, "Row #{number} has no balance. I can only read files for current accounts and savings so far, not credit cards." if cells["balance"].blank?

    balance = Money.parse(cells["balance"], CURRENCY) || raise(Unreadable, "I can't read the balance in row #{number}, so I haven't kept anything.")
    Row.new(date:, money:, balance:, details: describe(cells, date, money, balance))
  end

  def read_date(text)
    format = DATES.find { |pattern, _| text.match?(pattern) }&.last
    Date.strptime(text, format) if format
  rescue Date::Error
    nil
  end

  def describe(cells, date, money, balance)
    type = cells["type"].upcase
    description = shorten_numbers(cells["description"])
    party, *notes = pieces(description)
    {
      "transaction_amount" => {"currency" => CURRENCY, "amount" => money.abs.to_plain_s},
      "credit_debit_indicator" => money.negative? ? "DBIT" : "CRDT",
      "status" => "BOOK",
      "booking_date" => date.iso8601,
      (money.negative? ? "creditor" : "debtor") => {"name" => party},
      "remittance_information" => notes,
      "bank_transaction_code" => {"description" => TYPES.fetch(type, type)},
      "merchant_category_code" => SHOP_KINDS[type],
      # As it was in the file, apart from long numbers. The balance is always written the same way, to compare it.
      "natwest" => {"type" => type, "description" => description, "balance" => balance.to_plain_s}
    }.compact
  end

  # Transfers can have the other account's number in them, which may be another of the owner's. Its end is enough.
  def shorten_numbers(description)
    [HiddenNumbers::IBAN, LONG_NUMBER].reduce(description) do |text, pattern|
      text.gsub(pattern) { |found| (found.count("0-9") >= 8) ? " ending #{found.gsub(/\W/, "").last(4)} " : found }
    end.squish.gsub(/(\A|, ?)ending /) { "#{$1}Number ending " }
  end

  # Who it was, then everything else. NatWest puts it all together, such as "1234 05MAR26 , EXAMPLE SHOP , LEEDS GB".
  def pieces(description)
    parts = description.split(",").map(&:squish).compact_blank
    if (card = CARD.match(parts.first.to_s))
      parts = [card[:rest], *parts.drop(1), card[:card]].compact
    end
    party = parts.find { |part| part.match?(/[[:alpha:]]/) && !part.match?(CARD) } || parts.first
    parts.delete_at(parts.index(party)) if party
    [party, *parts]
  end

  # From the oldest to the newest. NatWest puts the newest first, but the file may have been sorted since. Only the balances
  # say which payment came first in a day.
  def in_order(rows)
    [rows.reverse, rows].map { |some| some.sort_by.with_index { |row, index| [row.date, index] } }.min_by { |some| gaps_in(some).size }
  end

  def gaps_in(rows)
    rows.each_cons(2).filter_map do |before, after|
      money = after.balance - after.money - before.balance
      Gap.new(after: before.date, before: after.date, money:) unless money.zero?
    end
  end
end
