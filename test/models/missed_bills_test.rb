require "test_helper"

class MissedBillsTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers
  include BankHelpers
  include ConnectedAppHelpers

  setup do
    travel_to PAYDAY.noon
    add_example_accounts
    checked @here
  end

  test "a monthly bill is missed once it's clearly late, for about two weeks" do
    monthly "Example Phones", "149", until_day: december(5)
    {january(12) => false, january(13) => true, january(26) => true, january(27) => false}.each do |day, missed|
      at day
      assert_equal missed, all.any?, day.to_s
    end
    at january(13)
    missed = all.sole
    assert_equal ["Example Phones", january(5), december(5), "149.00kr"], [missed.name, missed.due_on, missed.last_on, missed.money.to_s]
    assert_includes owner.movements.pluck(:id), missed.movement_id
    pay @here, "149", "Example Phones", january(13)
    assert_empty all
  end

  test "it isn't missed until there's a file with later days, whenever that was brought in" do
    monthly "Example Phones", "149", until_day: december(5)
    travel_to january(15).noon
    assert_empty all
    checked @here, until_day: january(12)
    assert_empty all
    checked @here, until_day: january(13)
    assert all.one?
  end

  test "a bank that's connected is known up to when it was asked" do
    monthly "Example Storage", "9", until_day: december(5), account: @abroad
    travel_to january(15).noon
    with_bank do |bank|
      bank_account = connect_bank(bank).bank_accounts.first
      bank_account.update!(account: @abroad, currency: "GBP", last_fetched_at: january(12).noon)
      assert_empty all
      bank_account.update!(last_fetched_at: Time.current)
      assert all.one?
      bank_account.update!(missing_from: december(20), missing_until: january(3))
      assert_empty all
      bank_account.update!(missing_from: december(1), missing_until: december(10))
      assert all.one?
    end
  end

  test "it may have come on a day that's missing between two files" do
    monthly "Example Phones", "149", until_day: december(5)
    at january(15)
    assert all.one?
    from_file = ->(day, amount, balance) { @here.bank_transactions.create!(source: FileAdder::SOURCE, date: day, minor_units: amount, details: {"natwest" => {"balance" => balance}}) }
    from_file.call(december(31), -1_00, "1000.00")
    from_file.call(january(10), -1_00, "999.00")
    assert all.one?
    from_file.call(january(11), -1_00, "500.00")
    assert_empty all
  end

  test "an account with payments added by hand is known up to the latest one" do
    monthly "Example Storage", "9", until_day: december(5), account: @abroad
    travel_to january(15).noon
    assert_empty all
    pay @abroad, "3", "Example Café", january(14)
    assert_equal ["Example Storage"], all.map(&:name)
  end

  test "something weekly is missed if it always costs the same, and otherwise it's a habit" do
    fridays = days { |date| date.friday? && date > PAYDAY - 90 }
    pay @here, "300", "Pocket money", fridays
    fridays.each.with_index { |date, index| pay @here, (100 + index).to_s, "Example Supermarket", date }
    at january(5)
    assert_equal ["Pocket money"], all.map(&:name)
  end

  test "something that comes and goes isn't missed" do
    pay @here, "149", "Example Haircuts", [0, 1, 2, 4, 5].map { |back| december(5) << back }
    at january(15)
    assert_empty all
  end

  test "a bill paid from another account, or at another price, has come" do
    monthly "Example Phones", "149", until_day: december(5)
    monthly "Example Power", "400", until_day: december(5)
    at january(15)
    assert_equal ["Example Phones", "Example Power"], all.map(&:name)
    pay @pocket, "149", "Example Phones", january(5)
    pay @pocket, "30", "Example Power", january(5)
    assert_equal ["Example Power"], all.map(&:name)
  end

  test "it has come if another bank says it differently, or it was paid in another currency" do
    ["Example Phones", "Example Power A/S", "Example Gym"].each { |name| monthly name, "149", until_day: december(5) }
    at january(15)
    assert_equal 3, all.size
    pay @pocket, "149", "EXAMPLE PHONES LTD DD", january(5)
    pay @abroad, "15", "Example Power", january(6)
    assert_equal ["Example Gym"], all.map(&:name)
  end

  test "it has come if it was joined into a transfer" do
    monthly "Standing order", "500", until_day: december(5)
    at january(15)
    assert all.one?
    owner.movements.new(kind: "transfer").record(description: "Standing order", date: january(5), from: @here, to: @abroad, amount: Money.parse("500", "DKK"), arriving: Money.parse("55", "GBP"))
    assert_empty all
  end

  test "one that the owner named has come too if it was joined into a transfer" do
    dates = (0..3).map { |back| december(5) << back }
    rows = dates.map { |on| said(on, "Online Payment", "149") }
    rows.each { |row| row.movement.give_own_name("Example Cloud") }
    # The bank says the same about other things, so it's only regular because of its name.
    dates.each { |on| [9, 15, 20].each { |later| said(on + later, "Online Payment", (later * 31).to_s) if on + later <= Date.current } }
    at january(14)
    assert_equal ["example cloud"], all.map { |missed| missed.regular.key }
    paid = said(january(5), "Online Payment", "149")
    savings = add_account("Rainy day", kind: "savings", opened_on: Date.new(2024, 12, 1))
    into = add_movement("income", "149", account: savings, description: "From here", date: january(5))
    savings.bank_transactions.create!(source: "example", date: january(5), minor_units: 149_00, details: bank_payment("149", "From here", on: january(5)), movement: into)
    rule = owner.transfer_rules.create!(from_account: @here, to_account: savings, leaving_words: "online payment", arriving_words: "from here", accepted: true)
    assert paid.movement.join(into, rule:)
    assert_equal "Transfer", paid.reload.movement.description
    assert_empty all
  end

  test "it isn't missed if the owner has said that they've paid it" do
    monthly "Example Phones", "149", until_day: december(5)
    at january(15)
    expected = owner.expected_payments.create!(name: "Phones", amount: "900", account: @pocket, paid_on: january(12))
    assert all.one?
    expected.update!(amount: "149")
    assert_empty all
    expected.update!(removed_at: Time.current)
    assert all.one?
  end

  test "money moved between the owner's own accounts is up to them" do
    move @here, @pocket, "500", days { |date| date.day == 5 }
    at january(15)
    assert_empty all
  end

  test "the plan keeps track of what it has once, and knows what the owner has ticked off" do
    monthly "Example Phones", "149", until_day: december(5)
    line = start_plan(january(29)).lines.find_by!(name: "Example Phones")
    at january(15)
    assert_empty all
    assert_equal ["Example Phones"], Overview.new(owner).late.map(&:name)
    assert_empty Overview.new(owner).missed_bills
    assert all(app:).one?
    line.update!(times: 2)
    assert all.one?
    line.update!(paid: true)
    assert_empty all
    assert_empty all(app:)
  end

  test "an app only hears about one in the plan once the plan says that it's late" do
    monthly "Example Phones", "149", until_day: december(5)
    line = start_plan(january(29)).lines.find_by!(name: "Example Phones")
    line.update!(due_on: january(12))
    at january(15)
    assert_empty Overview.new(owner).late
    assert_empty all(app:)
    at january(16)
    assert_equal ["Example Phones"], Overview.new(owner).late.map(&:name)
    assert all(app:).one?
  end

  test "an app doesn't hear about one that the plan has seen paid under another name" do
    monthly "Example Phones", "149", until_day: december(5)
    start_plan(january(29)).lines.find_by!(name: "Example Phones").update!(name: "Mobile")
    at january(15)
    assert all(app:).one?
    expected = owner.expected_payments.create!(name: "Mobile", amount: "149", account: @here, paid_on: january(14))
    assert_empty all(app:)
    # An app could be guessing what the owner calls it.
    expected.update!(made_by: "Claude")
    assert all(app:).one?
  end

  test "the plan only keeps track of the one it's for" do
    monthly "Example Phones", "149", until_day: december(5)
    at january(15)
    line = start_plan(Date.new(2027, 2, 15)).lines.find_by!(name: "Example Phones")
    assert_equal Date.new(2027, 2, 5), line.due_on
    assert all.one?
    line.update!(paid: true)
    assert all.one?
    line.update!(due_on: nil, paid: false)
    assert all.one?
  end

  test "the plan knows one that the owner added by name" do
    monthly "Example Phones", "149", until_day: december(5)
    plan = start_plan(january(29))
    plan.lines.destroy_all
    at january(15)
    assert all.one?
    line = plan.lines.create!(kind: "other", name: "Phones", amount: "149", account: @here, due_on: january(5))
    assert_empty all
    line.update!(due_on: nil)
    assert all.one?
    line.update!(paid: true)
    assert_empty all
  end

  test "one that was ticked off in the last plan stays that way" do
    monthly "Example Phones", "149", until_day: december(5)
    line = start_plan(january(15)).lines.find_by!(name: "Example Phones")
    at january(15)
    start_plan(Date.new(2027, 2, 15)).lines.destroy_all
    travel_to january(16).noon
    assert all.one?
    line.update!(paid: true)
    assert_empty all
  end

  private

  def december(day) = Date.new(2026, 12, day)

  def january(day) = Date.new(2027, 1, day)

  def monthly(name, amount, until_day:, account: @here) = pay(account, amount, name, (0..6).map { |back| until_day << back })

  def at(day)
    travel_to day.noon
    checked @here
  end

  def start_plan(ends_on) = Plan.start(User.find(owner.id), account_ids: [@here.id], ends_on:)

  def checked(account, until_day: Date.current)
    owner.file_imports.create!(account:, fingerprint: "example", payments: [], first_on: until_day - 7, last_on: until_day,
      opening_minor_units: 0, closing_minor_units: 0, gaps: [], imported_at: Time.current)
  end

  def app = @app ||= make_token.connected_app

  def all(**) = MissedBills.new(User.find(owner.id), **).all

  # Something that the bank says left this account.
  def said(on, name, amount)
    movement = add_movement("spending", amount, account: @here, description: name, date: on)
    @here.bank_transactions.create!(source: "example", date: on, minor_units: -Integer(amount) * 100, details: bank_payment("-#{amount}", name, on:), movement:)
  end
end
