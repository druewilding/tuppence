require "test_helper"

class SafeToSpendTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers

  setup do
    travel_to PAYDAY.noon
    @here = add_account("Here", opened_on: Date.new(2024, 12, 1), starting_balance: "10000")
    @pocket = add_account("Pocket", opened_on: Date.new(2024, 12, 1), starting_balance: "100")
    @abroad = add_account("Abroad", currency: "GBP", opened_on: Date.new(2024, 12, 1), starting_balance: "500")
    @rainy = add_account("Rainy day", kind: "savings", opened_on: Date.new(2024, 12, 1), starting_balance: "7000")
    @plan = Plan.start(owner, account_ids: [@here.id, @pocket.id, @abroad.id], ends_on: Date.new(2027, 1, 29))
    @plan.lines.destroy_all
    line("bill", "Example Union", "1000")
    line("transfer", "To Pocket", "500", to_account: @pocket)
    line("category", "Eating out", "800", category: owner.accounts.categories.find_by!(name: "Eating out"))
    line("unexpected", "Unexpected", "600")
    line("buffer", "Buffer", "400")
    line("savings", "Savings", "700")
    line("other", "Money back", "-300")
    travel_to Date.new(2027, 1, 3).noon
  end

  test "is the balance without everything the plan needs, and without what hasn't arrived" do
    here = safe(@here)
    assert_equal [10_000_00, 1500_00, 800_00, 1700_00, 300_00, 6000_00], [here.balance, here.pay, here.everyday, here.aside, here.arriving, here.amount].map(&:minor_units)
    assert_equal [100_00, 500_00], [safe(@pocket).amount, safe(@pocket).arriving].map(&:minor_units)
    assert_matches_the_plan
  end

  test "keeps up with payments" do
    pay(@here, "1000", "Example Union", Date.current)
    move(@here, @pocket, "500", Date.current)
    pay(@here, "300", "Example Café", Date.current, category: "Eating out")
    assert_equal [0, 500_00, 6000_00], [safe(@here).pay, safe(@here).everyday, safe(@here).amount].map(&:minor_units)
    assert_equal [600_00, 0], [safe(@pocket).amount, safe(@pocket).arriving].map(&:minor_units)
    assert_equal [["Eating out", 500_00, 0]], pots

    # What went over comes off what was kept for the unexpected.
    pay(@here, "650", "Example Café", Date.current, category: "Eating out")
    assert_equal [["Eating out", 0, 150_00]], pots
    assert_equal 6000_00, safe(@here).amount.minor_units
    assert_matches_the_plan
  end

  test "is nothing when the plan doesn't fit, and says how much it's short" do
    assert_equal ["fits", nil], [safe(@here).status, safe(@here).short_by]
    line("other", "Example Boat", "9000")
    here = safe(@here)
    assert_equal ["short", 0, -2700_00, 2700_00], [here.status, here.amount.minor_units, here.once_arrived.minor_units, here.short_by.minor_units]
    # It takes from what's spare in the others.
    assert_equal [0, -2100_00], total("DKK")
    line("other", "Boat sold", "-2650")
    assert_equal ["short", 50_00], [safe(@here).status, safe(@here).short_by.minor_units]
    assert_equal [50_00, 550_00], total("DKK")
    assert_matches_the_plan
  end

  test "an account that's waiting for money has nothing spare yet, and takes nothing from the others" do
    line("category", "Groceries", "450", account: @pocket, category: owner.accounts.categories.find_by!(name: "Groceries"))
    pocket = safe(@pocket)
    assert_equal ["waiting", 0, 150_00, nil], [pocket.status, pocket.amount.minor_units, pocket.once_arrived.minor_units, pocket.short_by]
    assert_equal [6000_00, 6450_00], total("DKK")
    assert_matches_the_plan
  end

  test "a transfer with a minus leaves the account it's to" do
    @plan.lines.find_by!(name: "To Pocket").destroy!
    line("transfer", "Back from Pocket", "-40", to_account: @pocket)
    assert_equal [40_00, 60_00], [safe(@pocket).pay, safe(@pocket).amount].map(&:minor_units)
    assert_equal 340_00, safe(@here).arriving.minor_units
    assert_matches_the_plan
  end

  test "adds up the accounts in the plan, with each currency apart" do
    assert_equal [["DKK", 6100_00, 800_00, 6900_00], ["GBP", 500_00, 0, 500_00]],
      SafeToSpend.new(owner).totals.map { |total| [total.amount.currency, total.amount.minor_units, total.arriving.minor_units, total.once_arrived.minor_units] }
  end

  test "adds up each everyday category across accounts, and spreads it over the weeks until payday" do
    eating_out = owner.accounts.categories.find_by!(name: "Eating out")
    line("category", "Eating out", "101", account: @pocket, category: eating_out)
    line("category", "Groceries", "270", account: @pocket, category: owner.accounts.categories.find_by!(name: "Groceries"))
    line("category", "Eating out", "54", account: @abroad, category: eating_out)
    # 27 days are left, counting today and payday.
    assert_equal [["Eating out", 901_00, 0, 233_59], ["Groceries", 270_00, 0, 70_00]], shared_pots("DKK")
    assert_equal [["Eating out", 54_00, 0, 14_00]], shared_pots("GBP")

    # Going over in one account doesn't use up what's left in another.
    pay(@here, "850", "Example Café", Date.current, category: "Eating out")
    assert_equal ["Eating out", 101_00, 50_00, 26_18], shared_pots("DKK").first

    # In the last week, it's all of what's left.
    travel_to Date.new(2027, 1, 23).noon
    assert_equal ["Eating out", 101_00, 50_00, 101_00], shared_pots("DKK").first
    travel_to Date.new(2027, 1, 29).noon
    assert_equal ["Eating out", 101_00, 50_00, 101_00], shared_pots("DKK").first
  end

  test "an account outside the plan only has a balance" do
    rainy = safe(@rainy)
    assert_equal [7000_00, false, nil, nil], [rainy.balance.minor_units, rainy.planned?, rainy.amount, rainy.status]
    assert_equal @rainy, SafeToSpend.new(owner).lines.last.account
  end

  test "without a plan, or once it's over, there are only balances" do
    travel_to Date.new(2027, 1, 29).noon
    assert_predicate SafeToSpend.new(owner), :plan
    travel_to Date.new(2027, 1, 30).noon
    after = SafeToSpend.new(owner)
    assert_nil after.plan
    assert_empty after.totals
    assert_equal 4, after.lines.size
    assert after.lines.none?(&:planned?)
  end

  test "says when an account was last checked, even if nothing had happened in it, and leaves out closed accounts" do
    assert_nil safe(@abroad).checked_on
    owner.file_imports.create!(account: @abroad, fingerprint: "example", payments: [], first_on: Date.new(2026, 12, 1), last_on: Date.new(2026, 12, 31),
      opening_minor_units: 0, closing_minor_units: 0, gaps: [], imported_at: Time.current)
    @abroad.bank_transactions.create!(minor_units: -1_00, date: Date.new(2026, 12, 1), details: {})
    assert_equal [Date.current, Date.new(2026, 12, 1)], [safe(@abroad).checked_on, safe(@abroad).latest_payment_on]

    add_account("Old").close
    assert_not_includes SafeToSpend.new(owner).lines.map { |some| some.account.name }, "Old"
  end

  test "bringing in an older file doesn't make an account look checked today" do
    import = ->(first_on, last_on) do
      owner.file_imports.create!(account: @abroad, fingerprint: "example", payments: [], first_on:, last_on:, opening_minor_units: 0, closing_minor_units: 0, gaps: [], imported_at: Time.current)
    end
    travel_to(Date.new(2026, 12, 1).noon) { import.call(Date.new(2026, 11, 1), Date.new(2026, 11, 30)) }
    import.call(Date.new(2026, 1, 1), Date.new(2026, 6, 30))
    assert_equal Date.new(2026, 12, 1), safe(@abroad).checked_on
    # One that ends on the same day has been asked for again since, without anything new in it.
    import.call(Date.new(2026, 11, 20), Date.new(2026, 11, 30))
    assert_equal Date.current, safe(@abroad).checked_on
  end

  private

  def line(kind, name, amount, account: @here, **) = @plan.lines.create!(kind:, name:, amount:, account:, **)

  def safe(account) = SafeToSpend.new(owner.reload).lines.find { |line| line.account == account }

  def total(currency) = SafeToSpend.new(owner.reload).totals.find { |some| some.amount.currency == currency }.then { |some| [some.amount.minor_units, some.once_arrived.minor_units] }

  def pots = safe(@here).pots.map { |pot| [pot.name, pot.left.minor_units, pot.over.minor_units] }

  def shared_pots(currency)
    SafeToSpend.new(owner.reload).totals.find { |some| some.amount.currency == currency }.pots.map { |pot| [pot.name, pot.left.minor_units, pot.over.minor_units, pot.per_week.minor_units] }
  end

  # The Plan page counts what's still to arrive as well.
  def assert_matches_the_plan
    [@here, @pocket, @abroad].each { |account| assert_equal @plan.reload.left(account), safe(account).once_arrived }
  end
end
