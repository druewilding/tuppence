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

  test "everyday spending is halfway between the middle months" do
    pay(@here, "20", "Old shop", PAYDAY - 200, category: "Shopping")
    [70, 150, 250, 510, 540, 1065].each_with_index { |amount, back| pay(@here, amount.to_s, "Shop #{("a".."f").to_a[back]}", PAYDAY - 30 * back - 5, category: "Shopping") }
    assert_equal 380_00, start(@here).lines.find_by!(kind: "category").minor_units
  end

  test "money sent abroad leaves one account and arrives in the other" do
    move(@here, @abroad, "12000", days { |date| date.day == 2 }, arriving: "1370")
    plan = start(@here, @abroad)
    line = plan.lines.find_by!(kind: "transfer")
    assert_equal ["Send to Abroad", "12000.00", "1370.00", "8.76kr for each £1"], [line.name, line.amount, line.arriving, line.price.to_s]
    assert_equal [-12000_00, 1370_00], [plan.left(@here) - plan.balance(@here), plan.left(@abroad) - plan.balance(@abroad)].map(&:minor_units)

    revise(plan, line, amount: "9.000,00", arriving: "1.000")
    assert_equal [-9000_00, 1000_00], [plan.left(@here) - plan.balance(@here), plan.left(@abroad) - plan.balance(@abroad)].map(&:minor_units)
    revise(plan, line, paid: "1")
    assert_equal [plan.balance(@here).minor_units, plan.balance(@abroad).minor_units + 1000_00], [plan.left(@here), plan.left(@abroad)].map(&:minor_units)
    revise(plan, line, arrived: "1")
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
    assert_equal [["Example Car Tax", "£350.00", "Due about Wed 3 Feb 2027, every year"], ["Example Campsite", "£436.00", "2 times around then last year, the last on Thu 5 Feb 2026"], ["Example Banquet", "£95.00", "Last year on Tue 20 Jan 2026"]],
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

  test "money that was sent abroad once, or a while ago, isn't expected again" do
    move(@abroad, @here, "2000", Date.new(2026, 12, 1), arriving: "17000")
    move(@here, @abroad, "12000", days(until_day: Date.new(2026, 9, 30)) { |date| date.day == 2 }, arriving: "1370")
    assert_empty start(@here, @abroad).lines.where(kind: "transfer")
  end

  test "a plan for three months has three months of spending, and the next goes back to one" do
    pay(@here, "210", "Example Café", days { |date| date.day % 10 == 0 }, category: "Eating out")
    long = start(@here, ends_on: PAYDAY + 90)
    category = long.lines.find_by!(kind: "category")
    assert_equal 1890_00, category.minor_units
    category.update!(minor_units: 1500_00)
    long.lines.find_by!(kind: "savings").update!(minor_units: 900_00)

    travel_to 1.minute.from_now
    assert_equal [500_00, 900_00], start(@here).lines.where(kind: %w[category savings]).order(:id).map(&:minor_units)
    assert_equal 500_00, start(@here, ends_on: PAYDAY + 35).lines.find_by!(kind: "category").minor_units
  end

  test "it remembers each account's own last plan" do
    start(@here).lines.find_by!(kind: "savings").update!(minor_units: 2000_00)
    start(@abroad)
    assert_equal 2000_00, start(@here).lines.find_by!(kind: "savings").minor_units
  end

  test "an account that joins later brings what's expected there, and leaves the rest alone" do
    pay(@here, "979", "Example Union", days { |date| date.day == 1 })
    move(@here, @pocket, "1500", days(&:friday?))
    pay(@pocket, "100", "Example Shop", days { |date| date.day % 10 == 0 }, category: "Groceries")
    pay(@pocket, "49", "Example Radio", days { |date| date.day == 5 })
    move(@pocket, @here, "25", days { |date| date.day == 7 })
    plan = start(@here)
    plan.lines.find_by!(name: "Example Union").update!(amount: "1200")
    plan.lines.create!(account: @here, kind: "other", name: "New shoes", amount: "600")
    before = plan.lines.reload.map { |line| line.attributes.except("to_account_id", "updated_at") }
    left = plan.reload.left(@here)

    assert_equal [@abroad, @pocket], plan.other_accounts.to_a
    assert_equal @pocket, plan.add_account(@pocket.id)
    assert_equal before, plan.lines.where(account: @here).map { |line| line.attributes.except("to_account_id", "updated_at") }
    assert_equal @pocket, plan.lines.find_by!(name: "To Pocket").to_account
    assert_equal [["bill", "Example Radio", 49_00], ["transfer", "To Here", 25_00], ["category", "Groceries", 300_00], ["unexpected", "Unexpected", 0], ["savings", "Savings", 0], ["buffer", "Buffer", 0]],
      plan.lines.where(account: @pocket).map { |line| [line.kind, line.name, line.minor_units] }
    # Only what now arrives from there is different.
    assert_equal left.minor_units + 25_00, plan.left(@here).minor_units
    assert_equal plan.balance(@pocket).minor_units + 7500_00 - 49_00 - 25_00 - 300_00, plan.left(@pocket).minor_units

    assert_nil plan.add_account(@pocket.id)
    assert_equal 2, plan.plan_accounts.count
  end

  test "an account that joins halfway counts what's happened since the plan was made" do
    move(@here, @pocket, "1500", days(&:friday?))
    pay(@pocket, "100", "Example Shop", days { |date| date.day % 10 == 0 }, category: "Groceries")
    plan = start(@here)
    travel_to Date.new(2027, 1, 12).noon
    [1, 8].each { |day| move(@here, @pocket, "1500", Date.new(2027, 1, day)) }
    pay(@pocket, "120", "Example Shop", Date.new(2027, 1, 10), category: "Groceries")
    left = plan.reload.left(@here)
    plan.add_account(@pocket.id)
    assert_equal left, plan.left(@here)
    assert_equal plan.balance(@pocket).minor_units + 3 * 1500_00 - 180_00, plan.left(@pocket).minor_units
  end

  test "money the owner said was sent isn't expected in an account that joins" do
    move(@here, @pocket, "1500", days(&:friday?))
    plan = start(@here)
    plan.lines.find_by!(name: "To Pocket").update!(paid: true)
    plan.reload.add_account(@pocket.id)
    assert_equal plan.balance(@pocket), plan.left(@pocket)
  end

  test "what an account that's newer than the plan already had in it isn't for the plan" do
    plan = start(@here)
    travel_to PAYDAY.noon + 2.days
    late = add_account("Late", opened_on: Date.new(2026, 12, 1))
    pay(late, "50", "Example Shop", PAYDAY - 2, category: "Groceries")
    plan.add_account(late.id)
    plan.lines.find_by!(account: late, kind: "unexpected").update!(amount: "80")
    assert_equal plan.reload.balance(late).minor_units - 80_00, plan.left(late).minor_units
  end

  test "what happened before the plan isn't for it when an account joins, even if it only came in afterwards" do
    pay(@pocket, "100", "Example Shop", days { |date| date.day % 10 == 0 }, category: "Groceries")
    plan = start(@here)
    travel_to PAYDAY.noon + 3.days
    pay(@pocket, "70", "Example Shop", PAYDAY - 2, category: "Groceries")
    plan.add_account(@pocket.id)
    assert_equal plan.balance(@pocket).minor_units - 300_00, plan.left(@pocket).minor_units
  end

  test "money that counts as sent to an account that joins counts as arrived there too" do
    move(@here, @pocket, "1500", days(&:friday?))
    plan = start(@here)
    travel_to PAYDAY.noon + 1.day
    # The bank was late with this one.
    move(@here, @pocket, "1500", PAYDAY - 2)
    plan.reload.add_account(@pocket.id)
    assert_equal [4 * 1500_00] * 2, plan.lines.find_by!(name: "To Pocket").then { |line| [plan.progress.leaving(line), plan.progress.arriving(line)].map { |done| done.still.minor_units } }
    assert_equal plan.balance(@pocket).minor_units + 4 * 1500_00, plan.left(@pocket).minor_units
  end

  test "a bill paid on the day the plan starts doesn't come off the unexpected when its account joins" do
    pay(@pocket, "900", "Example Rent", days(until_day: PAYDAY - 1) { |date| date.day == 30 })
    # The next one is due after it ends.
    plan = Plan.start(owner, account_ids: [@here.id], ends_on: JANUARY - 1)
    travel_to PAYDAY.noon + 1.day
    pay(@pocket, "900", "Example Rent", PAYDAY)
    plan.add_account(@pocket.id)
    plan.lines.find_by!(account: @pocket, kind: "unexpected").update!(amount: "500")
    assert_equal plan.reload.balance(@pocket).minor_units - 500_00, plan.left(@pocket).minor_units
    assert_predicate plan.progress.leaving(plan.lines.find_by!(name: "Example Rent")), :seen?
  end

  test "a bill that was already paid when the plan was made isn't expected when its account joins" do
    pay(@pocket, "900", "Example Rent", days { |date| date.day == 30 })
    # The next one is due after it ends.
    plan = Plan.start(owner, account_ids: [@here.id], ends_on: JANUARY - 1)
    travel_to PAYDAY.noon + 1.day
    plan.add_account(@pocket.id)
    assert_not plan.lines.exists?(name: "Example Rent")
    assert_equal plan.balance(@pocket), plan.left(@pocket)
  end

  test "trying out an account shows what it would bring, and saves nothing" do
    move(@here, @pocket, "1500", days(&:friday?))
    pay(@pocket, "49", "Example Radio", days { |date| date.day == 5 })
    plan = start(@here)
    before = [plan.reload.lines.map(&:attributes), plan.left(@here)]
    tried = nil
    plan.try_out { tried = plan.add_account(@pocket.id).then { |account| [account, plan.lines_for(account).map(&:name), plan.left(account)] } }

    assert_equal [@pocket, ["Example Radio", "Unexpected", "Savings", "Buffer"]], tried.first(2)
    assert_equal [[@here], *before], [plan.accounts.to_a, plan.lines.map(&:attributes), plan.left(@here)]
    plan.add_account(@pocket.id)
    assert_equal tried.last, plan.left(@pocket)
  end

  test "taking an account out leaves what the others send it" do
    move(@here, @pocket, "1500", days(&:friday?))
    move(@pocket, @here, "25", days { |date| date.day == 7 })
    pay(@pocket, "49", "Example Radio", days { |date| date.day == 5 })
    plan = start(@here)
    travel_to Date.new(2027, 1, 5).noon
    move(@here, @pocket, "1500", Date.new(2027, 1, 1))
    alone = plan.reload.left(@here)
    plan.add_account(@pocket.id)

    assert_equal @pocket, plan.remove_account(@pocket.id)
    assert_equal [@here], plan.accounts.to_a
    assert_equal [@here.id], plan.lines.map(&:account_id).uniq
    assert_equal alone, plan.left(@here)
    assert_equal 1, plan.progress.leaving(plan.lines.find_by!(name: "To Pocket")).payments.size

    # It can come back, and the money arrives there again.
    plan.add_account(@pocket.id)
    assert_equal @pocket, plan.lines.find_by!(name: "To Pocket").to_account
  end

  test "money that changed currency and was almost all sent still counts as sent when its account goes" do
    plan = start(@here, @abroad)
    line = plan.lines.create!(account: @here, to_account: @abroad, kind: "transfer", name: "Send to Abroad", amount: "9000", arriving: "1000")
    travel_to PAYDAY.noon + 3.days
    move(@here, @abroad, "8700", PAYDAY + 2, arriving: "970")
    left = plan.reload.left(@here)
    assert_equal @abroad, plan.remove_account(@abroad.id)
    assert_equal left, plan.left(@here)
    # Nobody ticked it, so it isn't ticked when the account comes back.
    plan.add_account(@abroad.id)
    assert_equal [1000_00, false, false], line.reload.then { |back| [back.arriving_money.minor_units, back.paid, back.arrived] }
  end

  test "money sent to an account that's out of the plan still has to arrive if the account comes back" do
    plan = start(@here, @abroad)
    line = plan.lines.create!(account: @here, to_account: @abroad, kind: "transfer", name: "Send to Abroad", amount: "9000", arriving: "1000")
    travel_to PAYDAY.noon + 3.days
    # It has only left so far.
    owner.movements.new(kind: "spending").record(description: "Wise", date: PAYDAY + 2, from: @here, to: owner.ledger_account("spending"), amount: Money.parse("8700", "DKK"))
    left = plan.reload.left(@abroad)
    plan.remove_account(@abroad.id)
    plan.add_account(@abroad.id)
    assert_equal left, plan.left(@abroad)
    assert_equal plan.balance(@abroad).minor_units + 1000_00, left.minor_units
    assert_not line.reload.arrived
  end

  test "what would arrive is asked for again if what's sent has changed while the account was out" do
    plan = start(@here, @abroad)
    line = plan.lines.create!(account: @here, to_account: @abroad, kind: "transfer", name: "Send to Abroad", amount: "9000", arriving: "1000")
    plan.reload.remove_account(@abroad.id)
    assert plan.revise(ends_on: JANUARY, lines: {line.id.to_s => {"amount" => "4500"}})
    plan.add_account(@abroad.id)
    assert_equal [4500_00, 0], line.reload.then { |back| [back.minor_units, back.arriving_money.minor_units] }
    assert_equal plan.balance(@abroad), plan.left(@abroad)
  end

  test "the last account in a plan stays, and so does one that isn't in it" do
    plan = start(@here)
    assert_nil plan.remove_account(@here.id)
    assert_nil plan.remove_account(@pocket.id)
    assert_equal [@here], plan.reload.accounts.to_a
  end

  test "someone else's account, or a closed one, can't join" do
    plan = start(@here)
    add_account("Old").tap(&:close).then { |old| assert_nil plan.add_account(old.id) }
    assert_nil plan.add_account(owner.accounts.categories.first.id)
    assert_nil plan.add_account("")
    assert_equal 1, plan.reload.accounts.size
  end

  test "a plan goes when its only account does" do
    start(@here)
    both = start(@here, @abroad)
    @here.remove(even_if_used: true)
    assert_equal [both], owner.plans.to_a
  end

  test "nothing typed for how many times is once, and it can be more again" do
    move(@here, @pocket, "1500", days(&:friday?))
    plan = start(@here)
    line = plan.lines.find_by!(kind: "transfer")
    ["", "3"].each { |typed| revise(plan, line, times: typed) }
    assert_equal [3, true], line.reload.then { |saved| [saved.times, saved.repeats] }
    assert_not plan.revise(ends_on: JANUARY, lines: {line.id.to_s => {"times" => "0"}})
    assert_kind_of Money, plan.left(@here)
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
