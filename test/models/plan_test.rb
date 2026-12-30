require "test_helper"

class PlanTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers

  JANUARY = Date.new(2027, 1, 29)

  setup do
    travel_to PAYDAY.noon
    add_example_accounts
  end

  test "a new plan has what's due, what's usually spent, and room for the rest" do
    pay(@here, "979", "Example Union", days { |date| date.day == 1 })
    move(@here, @pocket, "1500", days(&:friday?))
    pay(@here, "210", "Example Café", days { |date| date.day % 10 == 0 }, category: "Eating out")
    pay(@here, "95", "Odd Thing", [PAYDAY - 100, PAYDAY - 40], category: "Presents")
    plan = start(@here)

    assert_equal [["bill", "Example Union", 979_00, 1], ["transfer", "To Pocket", 1500_00, 5], ["category", "Eating out", 630_00, 1],
      ["unexpected", "Unexpected", 0, 1], ["savings", "Savings", 0, 1], ["buffer", "Buffer", 0, 1]], plan.lines.map { |line| [line.kind, line.name, line.minor_units, line.times] }
    assert_equal plan.balance(@here).minor_units - 979_00 - 7500_00 - 630_00, plan.left(@here).minor_units
  end

  test "money sent abroad leaves one account and arrives in the other" do
    move(@here, @abroad, "12000", days { |date| date.day == 2 }, arriving: "1370")
    plan = start(@here, @abroad)
    line = plan.lines.find_by!(kind: "transfer")
    assert_equal ["Send to Abroad", "12000.00", "1370.00", "8.76 DKK for each GBP"], [line.name, line.amount, line.arriving, line.price.to_s]
    assert_equal [-12000_00, 1370_00], [plan.left(@here) - plan.balance(@here), plan.left(@abroad) - plan.balance(@abroad)].map(&:minor_units)

    revise(plan, line, amount: "9.000,00", arriving: "1.000")
    assert_equal [-9000_00, 1000_00], [plan.left(@here) - plan.balance(@here), plan.left(@abroad) - plan.balance(@abroad)].map(&:minor_units)
    revise(plan, line, paid: "1")
    assert_equal [plan.balance(@here), plan.balance(@abroad)], [plan.left(@here), plan.left(@abroad)]
  end

  test "savings can go either way" do
    plan = start(@abroad)
    savings = plan.lines.find_by!(kind: "savings")
    revise(plan, savings, amount: "-260")
    assert_equal 260_00, (plan.left(@abroad) - plan.balance(@abroad)).minor_units
  end

  test "it saves everything or nothing" do
    plan = start(@here)
    savings, buffer = plan.lines.where(kind: %w[savings buffer]).order(:id).to_a
    lines = {savings.id.to_s => {"amount" => "500"}, buffer.id.to_s => {"amount" => "lots"}}
    assert_not plan.revise(ends_on: JANUARY, lines:)
    assert_equal ["500", "lots"], plan.lines.select { |line| [savings, buffer].include?(line) }.map(&:amount)
    assert_equal 0, savings.reload.minor_units

    assert_not plan.reload.revise(ends_on: JANUARY, lines: {}, added: {name: "", amount: "50", account_id: @here.id})
    assert_equal 3, plan.reload.lines.count
    assert plan.revise(ends_on: JANUARY, lines: {}, added: {name: "Caravan", amount: "50", account_id: @here.id, to_account_id: ""})
    assert_equal ["other", 50_00], plan.lines.find_by!(name: "Caravan").then { |line| [line.kind, line.minor_units] }
  end

  test "it points out what's due soon after payday, and what was paid this time last year" do
    [2025, 2026].each { |year| pay(@abroad, "350", "Example Car Tax", Date.new(year, 2, 3), category: "Transport") }
    pay(@abroad, "218", "Example Campsite", [Date.new(2026, 1, 8), Date.new(2026, 2, 5)], category: "Travel")
    pay(@abroad, "30", "Example Phones", days { |date| date.day == 27 })
    pay(@abroad, "900", "Example Roof", Date.new(2026, 5, 8), category: "Home")
    plan = start(@abroad)
    # The usual sort of thing is in with everyday spending, but something much bigger isn't.
    pay(@abroad, "12", "Example Café", days { |date| date.day % 10 == 0 }, category: "Eating out")
    pay(@abroad, "95", "Example Banquet", Date.new(2026, 1, 20), category: "Eating out")
    plan.destroy!
    plan = start(@abroad)
    forgotten = PlanSuggestions.new(plan).forgotten
    assert_equal [["Example Car Tax", "350.00 GBP", "Due about 3 February 2027, every year"], ["Example Campsite", "436.00 GBP", "2 times around then last year, the last on 5 February 2026"], ["Example Banquet", "95.00 GBP", "Last year on 20 January 2026"]],
      forgotten.map { |suggestion| [suggestion.name, suggestion.money.to_s, suggestion.why] }

    PlanSuggestions.new(plan).accept(forgotten[1].key)
    assert_equal ["Example Car Tax", "Example Banquet"], PlanSuggestions.new(plan.reload).forgotten.map(&:name)
    assert_nil PlanSuggestions.new(plan).accept("nonsense")
  end

  test "the next plan remembers what the owner decided, but not one-offs" do
    pay(@here, "210", "Example Café", days { |date| date.day % 10 == 0 }, category: "Eating out")
    plan = start(@here)
    plan.lines.find_by!(kind: "savings").update!(minor_units: 2000_00)
    plan.lines.find_by!(kind: "category").update!(minor_units: 400_00)
    plan.revise(ends_on: JANUARY, lines: {}, added: {name: "Caravan", amount: "50", account_id: @here.id})

    travel_to Date.new(2027, 1, 29).noon
    assert_equal({"category" => 400_00, "unexpected" => 0, "savings" => 2000_00, "buffer" => 0}, start(@here, ends_on: Date.new(2027, 2, 26)).lines.to_h { |line| [line.kind, line.minor_units] })
  end

  test "it needs one of the owner's accounts, and a sensible day" do
    assert_not_predicate start, :persisted?
    assert_not_predicate Plan.start(owner, account_ids: [owner.ledger_account("spending").id], ends_on: JANUARY), :persisted?
    assert_not_predicate start(@here, ends_on: Date.current), :persisted?
    assert_not_predicate start(@here, ends_on: Date.new(2028, 1, 1)), :persisted?
    assert_equal 0, Plan.count + PlanLine.count
  end

  test "planning leaves the ledger alone, and deleting an account takes its lines out" do
    move(@here, @abroad, "12000", days { |date| date.day == 2 }, arriving: "1370")
    before = Entry.count
    plan = start(@here, @abroad)
    assert_equal before, Entry.count
    @abroad.remove(even_if_used: true)
    plan = Plan.find(plan.id)
    assert_equal [@here], plan.ordered_accounts
    assert_nil plan.lines.find_by!(kind: "transfer").to_account
    assert_kind_of Money, plan.left(@here)
  end

  private

  def start(*accounts, ends_on: JANUARY) = Plan.start(owner, account_ids: accounts.map(&:id), ends_on:)

  def revise(plan, line, **changes)
    assert plan.reload.revise(ends_on: plan.ends_on, lines: {line.id.to_s => changes.stringify_keys}), plan.errors.full_messages.to_sentence
  end
end
