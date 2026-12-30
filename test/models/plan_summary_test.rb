require "test_helper"

class PlanSummaryTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers

  setup do
    travel_to PAYDAY.noon
    @here = add_account("Here", opened_on: Date.new(2024, 12, 1), starting_balance: "10000")
    @pocket = add_account("Pocket", opened_on: Date.new(2024, 12, 1), starting_balance: "100")
    @plan = Plan.start(owner, account_ids: [@here.id, @pocket.id], ends_on: Date.new(2027, 1, 29))
    @plan.lines.destroy_all
    line("bill", "Example Union", "1000", due_on: Date.new(2027, 1, 5))
    line("bill", "Example Phone", "200", due_on: Date.new(2027, 1, 2))
    line("transfer", "To Pocket", "500", to_account: @pocket, times: 4, repeats: true)
    line("category", "Eating out", "800", category: owner.accounts.categories.find_by!(name: "Eating out"))
    line("unexpected", "Unexpected", "600")
    line("buffer", "Buffer", "400")
    line("other", "Money back", "-300")
    travel_to Date.new(2027, 1, 3).noon
  end

  test "the slices are everything the money goes to, whatever has been paid so far" do
    before = {"Regular payments" => 1200_00, "Moving money" => 2000_00, "Everyday spending" => 800_00, "Unexpected" => 600_00, "Buffer" => 400_00, "Spare" => 5300_00}
    assert_equal before, slices
    # Everything there is, with what's expected.
    assert_equal 10_300_00, slices.values.sum

    pay(@here, "1000", "Example Union", Date.current)
    move(@here, @pocket, "500", Date.current)
    pay(@here, "300", "Example Café", Date.current, category: "Eating out")
    assert_equal before, slices
  end

  test "everything's paid once nothing is left to pay, whatever is still to arrive or to spend" do
    summaries = -> { @plan.reload && [@here, @pocket].map { |account| PlanSummary.new(@plan, account) } }
    assert_not PlanSummary.all_paid?(summaries.call)
    @plan.lines.where(kind: "transfer").update_all(paid: true)
    pay(@here, "1000", "Example Union", Date.current)
    assert_not PlanSummary.all_paid?(summaries.call)
    pay(@here, "200", "Example Phone", Date.current)
    assert PlanSummary.all_paid?(summaries.call)

    pay(@here, "20000", "Example Boat", Date.current)
    assert_not PlanSummary.all_paid?(summaries.call)
    @plan.lines.where(kind: %w[bill transfer]).destroy_all
    assert_not PlanSummary.all_paid?(summaries.call)
  end

  test "going over isn't counted twice" do
    pay(@here, "950", "Example Café", Date.current, category: "Eating out")
    assert_equal({"Everyday spending" => 950_00, "Unexpected" => 450_00, "Buffer" => 400_00, "Spare" => 5300_00}, slices.slice("Everyday spending", "Unexpected", "Buffer", "Spare"))
    assert_equal 10_300_00, slices.values.sum
    assert_equal [1.0, 0.25], summary.pots.values.flatten.map(&:share)
  end

  test "an amount to spend from that's ticked off is let go, so it isn't counted twice" do
    @plan.lines.where(name: ["Eating out", "Unexpected"]).update_all(paid: true)
    assert_equal({"Buffer" => 400_00, "Spare" => 6700_00}, slices.slice("Everyday spending", "Unexpected", "Buffer", "Spare"))
    assert_equal 10_300_00, slices.values.sum

    travel_to Date.new(2027, 2, 3).noon
    assert_empty slices
  end

  test "savings are put aside until it has all been moved, and then they're done" do
    saving = add_account("Rainy day", kind: "savings", opened_on: Date.new(2024, 12, 1))
    line("savings", "Savings", "900")
    before = slices
    move(@here, saving, "400", Date.current)
    assert_equal ["Savings", "Unexpected"], summary.pots.fetch("Putting aside").map(&:name)
    assert_not_includes summary.to_pay.map(&:name), "Savings"
    move(@here, saving, "500", Date.current)
    assert_equal ["Savings"], summary.finished.map(&:name)
    assert_equal ["Unexpected"], summary.pots.fetch("Putting aside").map(&:name)
    assert_equal before, slices
  end

  test "savings that are ticked off without being seen are let go, so they aren't counted twice" do
    saving = add_account("Rainy day", kind: "savings", opened_on: Date.new(2024, 12, 1))
    savings = line("savings", "Savings", "900")
    assert_equal({"Savings" => 900_00, "Spare" => 4400_00}, slices.slice("Savings", "Spare"))
    savings.update!(paid: true)
    assert_equal({"Spare" => 5300_00}, slices.slice("Savings", "Spare"))
    assert_equal 10_300_00, slices.values.sum

    # What was moved still counts.
    move(@here, saving, "400", Date.current)
    assert_equal({"Savings" => 400_00, "Spare" => 4900_00}, slices.slice("Savings", "Spare"))
    assert_equal 10_300_00, slices.values.sum
  end

  test "a transfer with a minus leaves the account it's to" do
    @plan.lines.find_by!(name: "To Pocket").destroy!
    back = line("transfer", "Back from Pocket", "-50", to_account: @pocket)
    assert_equal [["To Here", 50_00]], summary(@pocket).to_pay.map { |row| [row.name, row.still.minor_units] }
    assert_empty summary(@pocket).to_arrive
    assert_equal({"Moving money" => 50_00, "Spare" => 50_00}, slices(@pocket))
    assert_equal ["Money back", "Back from Pocket"], summary.to_arrive.map(&:name)

    # The same once it's done, whether or not Tuppence has seen it.
    back.update!(arrived: true)
    assert_equal 50_00, slices(@pocket)["Moving money"]
    back.update!(arrived: false)
    move(@pocket, @here, "50", Date.current)
    assert_equal ["To Here"], summary(@pocket).finished.map(&:name)
    assert_equal({"Moving money" => 50_00, "Spare" => 50_00}, slices(@pocket))
  end

  test "what's still to come is in order, and what's done isn't in it" do
    assert_equal ["Example Phone", "Example Union", "To Pocket"], summary.to_pay.map(&:name)
    assert_equal [["Money back", 300_00]], summary.to_arrive.map { |row| [row.name, row.still.minor_units] }
    assert_equal({"Everyday spending" => ["Eating out"], "Putting aside" => ["Unexpected"]}, summary.pots.transform_values { |rows| rows.map(&:name) })
    assert_equal [["From Here", 2000_00]], summary(@pocket).to_arrive.map { |row| [row.name, row.still.minor_units] }

    pay(@here, "210", "Example Phone", Date.current)
    @plan.lines.find_by!(name: "Example Union").update!(paid: true)
    assert_equal ["To Pocket"], summary.to_pay.map(&:name)
    assert_equal ["Example Phone", "Example Union"], summary.finished.map(&:name)
    # One without a payment is at the price that was planned.
    assert_equal 1210_00, slices["Regular payments"]
  end

  test "a plan that doesn't fit has no slice for what's left" do
    line("other", "Example Boat", "9000")
    assert_predicate summary.left, :negative?
    assert_not_includes slices.keys, "Spare"
  end

  test "a finished plan only has what was really paid" do
    pay(@here, "990", "Example Union", Date.current)
    travel_to Date.new(2027, 2, 3).noon
    assert_equal({"Regular payments" => 990_00}, slices)
  end

  test "a finished plan has spending that nothing in it was for" do
    @plan.lines.find_by!(name: "Unexpected").destroy!
    pay(@here, "990", "Example Union", Date.current)
    pay(@here, "2000", "Example Shop", Date.current)
    pay(@pocket, "30", "Example Kiosk", Date.current)
    assert_not_includes slices.keys, "Everything else"

    travel_to Date.new(2027, 2, 3).noon
    assert_equal({"Regular payments" => 990_00, "Everything else" => 2000_00}, slices)
    assert_equal({"Everything else" => 30_00}, slices(@pocket))
  end

  test "a finished plan puts other spending under what was kept for the unexpected" do
    pay(@here, "2000", "Example Shop", Date.current)
    travel_to Date.new(2027, 2, 3).noon
    assert_equal({"Unexpected" => 2000_00}, slices)
  end

  private

  def line(kind, name, amount, **) = @plan.lines.create!(kind:, name:, amount:, account: @here, **)

  def summary(account = @here) = PlanSummary.new(Plan.find(@plan.id), account)

  def slices(account = @here) = summary(account).doughnut.parts.to_h { |part| [part.name, part.money.minor_units] }
end
