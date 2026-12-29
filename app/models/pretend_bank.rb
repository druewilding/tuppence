# A made-up bank for trying things out on your own computer. It approves everything, and always tells the same story:
# each day's payments are the same however often you ask, and new days bring new ones.
class PretendBank
  NAME = "Pretend Bank"
  FIRST_DAY = Date.new(2025, 1, 1)
  HISTORY = 365

  ACCOUNTS = [
    {uid: "everyday", details: "Everyday account", cash_account_type: "CACC", currency: "DKK", iban: "DK0000000000001234"},
    {uid: "savings", details: "Rainy day savings", cash_account_type: "SVGS", currency: "DKK", iban: "DK0000000000005678"},
    {uid: "pounds", details: "Pounds", cash_account_type: "CACC", currency: "GBP", iban: "DK0000000000009012"}
  ].freeze

  SHOPS = {
    "Example Supermarket" => 80_00..450_00,
    "The Pretend Bakery" => 28_00..95_00,
    "Imaginary Trains" => 24_00..180_00,
    "Made-up Pizza" => 89_00..260_00,
    "No Such Bookshop" => 99_00..349_00
  }.freeze

  # What kind of shop each one is, which banks say about card payments. The landlord and the phones aren't paid by card.
  SHOP_KINDS = {
    "Example Supermarket" => "5411", "The Pretend Bakery" => "5462", "Imaginary Trains" => "4112", "Made-up Pizza" => "5812",
    "No Such Bookshop" => "5942", "Pretend Coffee" => "5814", "Imaginary Post Office" => "9402"
  }.freeze

  def banks(_country) = [{"name" => NAME, "maximum_consent_validity" => 180.days.to_i}]

  # Straight back, as if the owner had said yes.
  def start(bank:, country:, valid_until:, state:) = "/banks/approved?#{{code: "pretend", state:}.to_query}"

  def approve(_code)
    accounts = ACCOUNTS.map do |account|
      account.slice(:uid, :details, :cash_account_type, :currency)
        .merge(identification_hash: "pretend-#{account[:uid]}", account_id: {iban: account[:iban]}).deep_stringify_keys
    end
    {"session_id" => SecureRandom.uuid, "accounts" => accounts}
  end

  def close(_session_id) = {}

  def balances(uid, browser: {})
    sum = everything(uid).sum { |payment| payment[:minor_units] }
    [{"name" => "Booked", "balance_type" => "ITBD", "balance_amount" => amount(sum, uid)}]
  end

  def transactions(uid, from: nil, browser: {})
    from = [from, HISTORY.days.ago.to_date].compact.max
    everything(uid).select { |payment| payment[:date] >= from }.reverse.map { |payment| describe(payment, uid) }
  end

  private

  def everything(uid) = (FIRST_DAY..Date.current).flat_map { |date| send(:"#{uid}_on", date).map { |name, minor_units| {date:, name:, minor_units:} } }

  def everyday_on(date)
    random = Random.new(date.jd)
    payments = []
    payments << ["Pretend Landlord", -7_500_00] if date.day == 1
    payments << ["Example Phones", -149_00] if date.day == 5
    payments << ["The Example Company", 14_250_00] if date.day == 28
    SHOPS.to_a.sample(random.rand(0..2), random:).each { |shop, range| payments << [shop, -random.rand(range)] }
    # The same thing twice in a day is two payments, not a mistake.
    payments.push(["Pretend Coffee", -32_00], ["Pretend Coffee", -32_00]) if date.friday?
    payments << ["No Such Bookshop", 149_00] if date.day == 17
    payments << ["To rainy day savings", -250_00] if date.friday?
    payments
  end

  def savings_on(date)
    return [["Opening deposit", 12_000_00]] if date == FIRST_DAY

    payments = []
    payments << ["Interest", 21_35] if date.day == 1
    # What left the everyday account on Friday, unless that was before there was a bank.
    payments << ["From everyday account", 250_00] if date.monday? && date - 3 >= FIRST_DAY
    payments
  end

  def pounds_on(date)
    return [["Opening deposit", 400_00]] if date == FIRST_DAY

    (date.day == 12) ? [["Imaginary Post Office", -6_85]] : []
  end

  def describe(payment, uid)
    arriving = payment[:minor_units].positive?
    {
      "transaction_amount" => amount(payment[:minor_units].abs, uid),
      "credit_debit_indicator" => arriving ? "CRDT" : "DBIT",
      "status" => "BOOK",
      "booking_date" => payment[:date].iso8601,
      (arriving ? "debtor" : "creditor") => {"name" => payment[:name]},
      "remittance_information" => ["Card 0000"],
      "merchant_category_code" => (SHOP_KINDS[payment[:name]] unless arriving)
    }.compact
  end

  def amount(minor_units, uid)
    currency = ACCOUNTS.find { |account| account[:uid] == uid }[:currency]
    {"currency" => currency, "amount" => Money.new(minor_units:, currency:).to_plain_s}
  end
end
