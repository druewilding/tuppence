require "test_helper"

class PlanProgressTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers
  include BankHelpers
  include NatwestHelpers

  setup do
    travel_to PAYDAY.noon
    add_example_accounts
    @saving = add_account("Rainy day", kind: "savings", opened_on: Date.new(2024, 12, 1), starting_balance: "10000")
    @plan = owner.plans.create!(starts_on: PAYDAY, ends_on: Date.new(2027, 1, 29), accounts: [@here, @abroad])
    travel_to Date.new(2027, 1, 10).noon
  end

  test "a regular payment is ticked off when it comes in, whatever it cost" do
    bill = line("bill", "Example Power", 400_00, regular_key: "example power")
    before = left
    pay(@here, "320", "Example Power", today)
    assert_predicate done(bill), :seen?
    assert_equal before + 80_00, left
  end

  test "something much bigger or smaller with the same name isn't the bill" do
    small, big = [8_99, 12_99].map { |amount| line("bill", "Example Pay", amount, regular_key: "example pay") }
    unexpected = line("unexpected", "Unexpected", 100_00)
    before = left
    pay(@here, "45", "Example Pay", today)
    assert_equal [false, false, 45_00], [done(small).seen?, done(big).seen?, done(unexpected).used.minor_units]
    assert_equal before, left
    pay(@here, "8.99", "Example Pay", today)
    assert_equal [true, false], [done(small).seen?, done(big).seen?]
  end

  test "something paid several times is counted down" do
    pocket = line("transfer", "To Pocket", 1500_00, times: 5, repeats: true, regular_key: "to:#{@pocket.id}")
    before = left
    move(@here, @pocket, "1500", [today - 9, today - 2])
    move(@here, @pocket, "400", today - 1)
    assert_equal [2, 4500_00, false], done(pocket).then { |some| [some.payments.size, some.still.minor_units, some.seen?] }
    assert_equal before - 400_00, left
  end

  test "everyday spending comes off its category, with refunds, and then off the unexpected" do
    groceries = line("category", "Groceries", 1000_00, category: category("Groceries"))
    unexpected = line("unexpected", "Unexpected", 500_00)
    before = left
    pay(@here, "600", "Example Shop", today, category: "Groceries")
    add_movement("income", "100", account: @here, category_id: category("Groceries").id)
    assert_equal [500_00, 500_00, before], [done(groceries).still.minor_units, done(unexpected).still.minor_units, left]

    pay(@here, "700", "Example Shop", today, category: "Groceries")
    pay(@here, "50", "Example Vet", today, category: "Health")
    assert_equal [0, 250_00, before], [done(groceries).still.minor_units, done(unexpected).still.minor_units, left]
    pay(@here, "300", "Example Vet", today, category: "Health")
    assert_equal before - 50_00, left
  end

  test "sorting a payment moves it to its category" do
    groceries = line("category", "Groceries", 1000_00, category: category("Groceries"))
    unexpected = line("unexpected", "Unexpected", 500_00)
    pay(@here, "60", "Example Shop", today, category: nil)
    assert_equal [0, 60_00], [done(groceries), done(unexpected)].map { |some| some.used.minor_units }
    movement = owner.movements.newest_first.first
    movement.record(description: "Example Shop", date: today, from: @here, to: category("Groceries"), amount: Money.new(minor_units: 60_00, currency: "DKK"))
    assert_equal [60_00, 0], [done(groceries), done(unexpected)].map { |some| some.used.minor_units }
  end

  test "savings go down as money is put aside, or taken out" do
    savings = line("savings", "Savings", 2000_00)
    before = left
    move(@here, @saving, "1200", today)
    assert_equal [800_00, before], [done(savings).still.minor_units, left]
    assert_not_predicate done(savings), :finished?
    move(@here, @saving, "800", today)
    assert_equal [true, before], [done(savings).finished?, left]
    # Any more than that comes off what's left.
    move(@here, @saving, "100", today)
    assert_equal [true, before - 100_00], [done(savings).finished?, left]

    savings.update!(minor_units: -260_00)
    Movement.where(kind: "transfer").destroy_all
    before = left
    move(@saving, @here, "260", today)
    assert_equal [0, before], [done(savings).still.minor_units, left]
    assert_predicate done(savings), :finished?
  end

  test "each side of a transfer abroad is ticked off when its own bank says so" do
    sent = line("transfer", "Send to Abroad", 12000_00, to_account: @abroad, arriving_minor_units: 1370_00)
    before = [left, left(@abroad)]
    out = from_bank(@here, "-11900", "Example Exchange")
    rule = owner.transfer_rules.create!(from_account: @here, to_account: @abroad, leaving_words: out.payment.kind_of_words, arriving_words: "example exchange ltd", accepted: true)
    assert_equal [true, false], sides(sent)
    assert_equal [before.first + 100_00, before.last], [left, left(@abroad)]

    into = from_bank(@abroad, "1360", "Example Exchange Ltd")
    rule.update!(arriving_words: into.payment.kind_of_words)
    assert_equal [true, true], sides(sent)
    assert_equal before.last - 10_00, left(@abroad)
    totals = [left, left(@abroad)]
    assert out.movement.join(into.movement, rule:)
    assert_equal [true, true], sides(sent)
    assert_equal totals, [left, left(@abroad)]
  end

  test "money can be sent abroad a bit at a time" do
    sent = line("transfer", "Send to Abroad", 12000_00, to_account: @abroad, arriving_minor_units: 1370_00)
    before = [left, left(@abroad)]
    move(@here, @abroad, "3000", today - 1, arriving: "342.50")
    assert_equal [false, false], sides(sent)
    assert_equal before, [left, left(@abroad)]
    move(@here, @abroad, "9000", today, arriving: "1027.50")
    assert_equal [true, true], sides(sent)
    assert_equal before, [left, left(@abroad)]
  end

  test "money from savings that are in the plan too is an arrival" do
    @plan.accounts << @saving
    line("savings", "Savings", -500_00)
    back = line("other", "Holiday money", 700_00, account: @saving, to_account: @here)
    before = [left, left(@saving)]
    move(@saving, @here, "700", today)
    assert_equal [true, true], sides(back)
    assert_equal before, [left, left(@saving)]
  end

  test "something the owner added is recognised by its name" do
    caravan = line("other", "Caravan club", 880_00)
    pay(@here, "50", "THE CARAVAN CLUB L", today - 1)
    pay(@here, "875", "THE CARAVAN CLUB L", today)
    assert_equal [875_00], done(caravan).payments.map { |payment| payment.money.minor_units }
  end

  test "what the owner ticked off doesn't come off something else too" do
    shoes = line("other", "New shoes", 600_00)
    unexpected = line("unexpected", "Unexpected", 1000_00)
    before = left
    pay(@here, "550", "Example Feet", today, category: "Shopping")
    assert_equal 550_00, done(unexpected).used.minor_units
    shoes.update!(paid: true)
    assert_equal [0, before + 50_00], [done(unexpected).used.minor_units, left]
  end

  test "ticking something off leaves what belongs elsewhere alone, unless it's almost the same amount" do
    line("other", "New shoes", 600_00, paid: true)
    groceries = line("category", "Groceries", 1000_00, category: category("Groceries"))
    savings = line("savings", "Savings", 1000_00)
    bill = line("bill", "Example Power", 550_00, regular_key: "example power")
    pay(@here, "550", "Example Shop", today, category: "Groceries")
    move(@here, @saving, "550", today)
    pay(@here, "550", "Example Power", [today - 1, today])
    assert_equal [550_00, 550_00, 550_00], [groceries, savings, bill].map { |some| done(some).used.minor_units }
    pay(@here, "599", "Example Feet", today, category: "Groceries")
    assert_equal 550_00, done(groceries).used.minor_units
  end

  test "money can go both ways between two accounts" do
    @plan.accounts << @pocket
    there = line("other", "Over", 5000_00, to_account: @pocket)
    back = line("other", "Back", 1000_00, account: @pocket, to_account: @here)
    before = [left, left(@pocket)]
    move(@here, @pocket, "5000", today)
    assert_equal [[true, true], [false, false]], [sides(there), sides(back)]
    move(@pocket, @here, "1000", today)
    assert_equal [[true, true], [true, true]], [sides(there), sides(back)]
    assert_equal before, [left, left(@pocket)]
  end

  test "all of a transfer in one currency has to be sent" do
    sent = line("transfer", "To Pocket", 10000_00, regular_key: "to:#{@pocket.id}")
    move(@here, @pocket, "9000", today)
    assert_equal [false, 1000_00], done(sent).then { |some| [some.seen?, some.still.minor_units] }
  end

  test "older payments from a file that moves the account's start aren't new" do
    travel_to PAYDAY.noon
    monzo = add_account("Files", currency: "GBP", opened_on: PAYDAY - 2, starting_balance: "40")
    plan = owner.plans.create!(starts_on: PAYDAY, ends_on: Date.new(2027, 1, 29), accounts: [monzo])
    plan.lines.create!(kind: "unexpected", name: "Unexpected", minor_units: 100_00, account: monzo)
    left = plan.left(monzo)
    travel_to Date.new(2027, 1, 2).noon
    file = start_import([PAYDAY - 6, "POS", "EXAMPLE SHOP", "-60.00"], opening: "100.00")
    file.update!(account: monzo, import_token: "token", importing_since: Time.current)
    FileAdder.new(file, monzo).call
    assert_equal PAYDAY - 6, monzo.reload.opened_on
    assert_equal left, Plan.find(plan.id).left(monzo)
  end

  test "a bill that looks like one end of a transfer is still ticked off" do
    paid = from_bank(@here, "-500", "Example Exchange")
    owner.transfer_rules.create!(from_account: @here, to_account: @abroad, leaving_words: paid.payment.kind_of_words, arriving_words: "example", accepted: true)
    assert_predicate done(line("bill", "Example Exchange", 500_00, regular_key: paid.payment.kind_of_words)), :seen?
  end

  test "money that was already on its way isn't the transfer in the plan, unless the owner says it had left" do
    out = travel_to(PAYDAY.noon - 1.hour) { from_bank(@here, "-12000", "Example Exchange") }
    sent = line("transfer", "Send to Abroad", 12000_00, to_account: @abroad, arriving_minor_units: 1370_00)
    into = from_bank(@abroad, "1370", "Example Exchange Ltd")
    rule = owner.transfer_rules.create!(from_account: @here, to_account: @abroad, leaving_words: out.payment.kind_of_words, arriving_words: into.payment.kind_of_words, accepted: true)
    assert out.movement.join(into.movement, rule:)
    assert_equal [false, false], sides(sent)
    sent.update!(paid: true)
    assert_equal [false, true], sides(sent)
  end

  test "what was already in the balance, or is long ago, doesn't count" do
    travel_to(PAYDAY.noon - 1.hour) { pay(@here, "100", "Example Shop", PAYDAY, category: "Groceries") }
    groceries = line("category", "Groceries", 1000_00, category: category("Groceries"))
    pay(@here, "70", "Example Shop", PAYDAY - 20, category: "Groceries")
    assert_equal 0, done(groceries).used.minor_units
    # Banks can take a few days.
    pay(@here, "30", "Example Shop", PAYDAY - 2, category: "Groceries")
    assert_equal 30_00, done(groceries).used.minor_units
  end

  test "it doesn't ask about something that's been paid" do
    [2025, 2026].each { |year| pay(@here, "350", "Example Car Tax", Date.new(year, 2, 3), category: "Transport") }
    assert_equal ["Example Car Tax"], PlanSuggestions.new(Plan.find(@plan.id)).forgotten.map(&:name)
    pay(@here, "20", "Example Car Tax", today, category: "Transport")
    assert_equal 1, PlanSuggestions.new(Plan.find(@plan.id)).forgotten.size
    pay(@here, "350", "Example Car Tax", today, category: "Transport")
    assert_empty PlanSuggestions.new(Plan.find(@plan.id)).forgotten
  end

  private

  def today = Date.current

  def category(name) = owner.accounts.categories.find_by!(kind: "spending", name:)

  def line(kind, name, minor_units, account: @here, **) = @plan.lines.create!(kind:, name:, minor_units:, account:, **)

  def done(line) = Plan.find(@plan.id).then { |plan| plan.progress.leaving(plan.lines.find(line.id)) }

  def sides(line)
    plan = Plan.find(@plan.id)
    same = plan.saved_lines.find { |some| some.id == line.id }
    [plan.progress.leaving(same), plan.progress.arriving(same)].map(&:seen?)
  end

  def left(account = @here) = Plan.find(@plan.id).left(account).minor_units

  # A payment as a bank describes it, that nobody has sorted.
  def from_bank(account, amount, name)
    pay_in = !amount.start_with?("-")
    movement = add_movement(pay_in ? "income" : "spending", amount.delete("-"), account:, description: name)
    account.bank_transactions.create!(movement:, date: today, minor_units: movement.money_entries.sole.minor_units, details: bank_payment(amount, name, currency: account.currency))
  end
end
