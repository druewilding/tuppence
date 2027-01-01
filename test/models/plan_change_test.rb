require "test_helper"

class PlanChangeTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include ConnectedAppHelpers

  setup do
    @account = add_account(starting_balance: "10000")
    @plan = owner.plans.create!(starts_on: Date.current, ends_on: 20.days.from_now.to_date, accounts: [@account])
    @app = make_token.connected_app
    @food = @plan.lines.create!(kind: "category", name: "Eating out", minor_units: 2000_00, account: @account, category: category("Eating out"))
    @gym = @plan.lines.create!(kind: "bill", name: "Gym", minor_units: 300_00, account: @account, due_on: 3.days.from_now.to_date, paid: true)
  end

  test "undoing puts everything back as it was" do
    before = lines
    @food.minor_units = 1500_00
    change = PlanChange.make(@plan, app: @app, added: [new_line("Dentist")], changed: [@food], removed: [@gym])
    assert_equal ["Eating out", "Dentist"], names
    assert_equal %w[added changed removed], change.reload.parts.map(&:kind)
    assert_equal 3, change.undo
    assert_equal before, lines
    assert_equal [0, false], [change.undo, change.undoable?]
  end

  test "nothing's changed unless everything's valid" do
    before = lines
    bad = new_line(" ")
    assert_nil PlanChange.make(@plan, app: @app, added: [new_line("Dentist"), bad], removed: [@gym])
    assert_predicate bad.errors[:name], :any?
    assert_equal [before, 0], [lines, PlanChange.count]
  end

  test "what the owner has changed since stays" do
    dentist = new_line("Dentist")
    @food.minor_units = 1500_00
    change = PlanChange.make(@plan, app: @app, added: [dentist], changed: [@food], removed: [@gym])
    assert @plan.reload.revise(ends_on: @plan.ends_on, lines: {dentist.id.to_s => {"amount" => "900"}, @food.id.to_s => {"amount" => "1500"}})
    assert_nil dentist.reload.plan_change
    assert_equal 2, change.undo
    assert_equal [["Eating out", 2000_00], ["Gym", 300_00], ["Dentist", 900_00]].sort, @plan.lines.reload.map { |line| [line.name, line.minor_units] }.sort
  end

  test "saving the plan without changing a line leaves it the app's" do
    dentist = new_line("Dentist")
    change = PlanChange.make(@plan, app: @app, added: [dentist])
    assert @plan.reload.revise(ends_on: @plan.ends_on, lines: {dentist.id.to_s => {"amount" => "800.00", "paid" => "0"}})
    assert_equal change, dentist.reload.plan_change
  end

  test "changes to the same line are undone from the latest" do
    first, second = [1500_00, 1000_00].map do |minor_units|
      @food.minor_units = minor_units
      PlanChange.make(@plan, app: @app, changed: [@food])
    end
    assert_not first.undoable?
    assert_equal 1, second.undo
    assert_equal 1, first.undo
    assert_equal 2000_00, @food.reload.minor_units
  end

  test "changes can be undone in any order, a part at a time" do
    @food.minor_units = 1500_00
    first = PlanChange.make(@plan, app: @app, added: [new_line("Dentist")], changed: [@food])
    @food.minor_units = 1000_00
    second = PlanChange.make(@plan, app: @app, changed: [@food])
    assert_equal [1, nil, false], [first.undo, first.undone_at, first.undoable?]
    assert_equal 1, second.undo
    assert_equal 1, first.undo
    assert_equal [2000_00, true], [@food.reload.minor_units, first.undone_at?]

    # What's been undone stays undone, even if the owner chooses the same amount.
    @food.update!(minor_units: 1500_00)
    assert_not first.reload.undoable?
  end

  test "a regular payment that's there again doesn't come back twice" do
    @gym.update!(regular_key: "gym")
    change = PlanChange.make(@plan, app: @app, removed: [@gym])
    again = @plan.lines.create!(kind: "other", name: "Gym", minor_units: 300_00, account: @account, regular_key: "gym")
    assert_not change.undoable?
    again.destroy!
    assert_equal 1, change.undo
  end

  test "several regular payments to the same place all come back" do
    @gym.update!(regular_key: "gym")
    others = [100_00, 200_00].map { |minor_units| @plan.lines.create!(kind: "bill", name: "Gym", minor_units:, account: @account, regular_key: "gym") }
    before = lines
    first = PlanChange.make(@plan, app: @app, removed: [@gym])
    second = PlanChange.make(@plan, app: @app, removed: [others.first])
    assert_equal [1, 1], [first.undo, second.undo]
    third = PlanChange.make(@plan.reload, app: @app, removed: @plan.lines.where(regular_key: "gym").to_a)
    assert_equal 3, third.undo
    assert_equal before, lines
  end

  test "something swapped for a new line for the same thing can be swapped back" do
    before = lines
    change = PlanChange.make(@plan, app: @app, removed: [@food], added: [PlanLine.new(plan: @plan, account: @account, kind: "category", name: "Eating out", minor_units: 1, category: @food.category)])
    assert_equal 2, change.undo
    assert_equal before, lines
  end

  test "a transfer that comes back arrives in an account that has joined since" do
    pocket = add_account("Pocket")
    line = @plan.lines.create!(kind: "transfer", name: "To Pocket", minor_units: 500_00, account: @account, regular_key: "to:#{pocket.id}")
    change = PlanChange.make(@plan, app: @app, removed: [line])
    @plan.reload.add_account(pocket.id)
    assert_equal 1, change.reload.undo
    plan = Plan.find(@plan.id)
    assert_equal pocket, plan.lines.find(line.id).to_account
    assert_equal 500_00, plan.left(pocket).minor_units
  end

  test "a transfer that comes back only leaves if its account has been taken out since" do
    pocket = add_account("Pocket")
    @plan.add_account(pocket.id)
    line = @plan.lines.create!(kind: "transfer", name: "To Pocket", minor_units: 100_00, account: @account, to_account: pocket)
    change = PlanChange.make(@plan, app: @app, removed: [line])
    @plan.reload.remove_account(pocket.id)
    assert_equal 1, change.reload.undo
    assert_equal [nil, "to:#{pocket.id}"], @plan.lines.find_by!(name: "To Pocket").then { |back| [back.to_account, back.regular_key] }
  end

  test "a transfer that comes back is still as good as sent, even if its account has been taken out" do
    abroad = add_account("Abroad", currency: "GBP")
    @plan.add_account(abroad.id)
    line = @plan.lines.create!(kind: "transfer", name: "Send to Abroad", amount: "9000", arriving: "1000", account: @account, to_account: abroad)
    travel 1.minute
    owner.movements.new(kind: "transfer").record(description: "Wise", date: Date.current, from: @account, to: abroad, amount: Money.parse("8700", "DKK"), arriving: Money.parse("970", "GBP"))
    left = @plan.reload.left(@account)
    change = PlanChange.make(@plan, app: @app, removed: [line])
    @plan.reload.remove_account(abroad.id)
    assert_equal 1, change.reload.undo
    assert_equal left, @plan.reload.left(@account)
  end

  test "a transfer that was added can be undone wherever its account is" do
    pocket = add_account("Pocket")
    @plan.add_account(pocket.id)
    out, back = Array.new(2) { |index| PlanChange.make(@plan, app: @app, added: [new_line("Pocket money #{index}").tap { |line| line.to_account = pocket }]) }
    @plan.reload.remove_account(pocket.id)
    assert_equal 1, out.reload.undo
    @plan.reload.add_account(pocket.id)
    assert_equal 1, back.reload.undo
    assert_not @plan.lines.exists?(["name LIKE ?", "Pocket money%"])
  end

  test "what's kept for the unexpected doesn't come back twice" do
    pocket = add_account("Pocket")
    @plan.add_account(pocket.id)
    change = PlanChange.make(@plan, app: @app, removed: @plan.lines.where(account: pocket, kind: %w[unexpected savings buffer]).to_a)
    @plan.reload.remove_account(pocket.id)
    @plan.add_account(pocket.id)
    assert_not change.reload.undoable?
    assert_equal 1, @plan.lines.where(account: pocket, kind: "unexpected").count
  end

  test "a category that has gone, or is there again, can't go back" do
    change = PlanChange.make(@plan, app: @app, removed: [@food])
    again = @plan.lines.create!(kind: "category", name: "Eating out", minor_units: 1, account: @account, category: category("Eating out"))
    assert_not change.undoable?
    again.destroy!
    assert_predicate change, :undoable?
    category("Eating out").remove_category
    assert_not change.reload.undoable?
  end

  test "a plan that's over stays as it was" do
    change = PlanChange.make(@plan, app: @app, removed: [@gym])
    travel_to 30.days.from_now
    assert_not change.reload.undoable?
  end

  test "only looks up which names an app may see for one that would fit its line" do
    PlanChange.make(@plan, app: @app, added: [new_line("Dentist")])
    @app.destroy!
    travel 1.minute
    asked = 0
    replace_method(PayeeSummary, :new, ->(*args, **options) { (asked += 1) && allocate.tap { it.send(:initialize, *args, **options) } }) do
      add_movement("spending", "800", account: @account, description: "Bakery")
      done = @plan.reload.progress.leaving(@plan.lines.find_by!(name: "Dentist"))
      assert_equal [[], 0], [done.payments, asked]

      # The app might not be allowed to see this one, and the owner typed it in, so it could be a person.
      add_movement("spending", "800", account: @account, description: "Dentist")
      done = @plan.reload.progress.leaving(@plan.lines.find_by!(name: "Dentist"))
      assert_equal [[], 1], [done.payments, asked]
    end
  end

  test "it stays when its app is disconnected, and goes with its plan" do
    change = PlanChange.make(@plan, app: @app, added: [new_line("Dentist")])
    @app.destroy!
    assert_equal ["Claude", nil], change.reload.then { |some| [some.app_name, some.connected_app] }
    assert_predicate change, :undoable?
    @plan.reload.destroy!
    assert_equal [0, 0], [PlanChange.count, PlanLine.count]
  end

  private

  def new_line(name) = PlanLine.new(plan: @plan, account: @account, kind: "other", name:, minor_units: 800_00)

  def names = @plan.lines.reload.map(&:name)

  def lines = @plan.lines.reload.map { |line| PlanChange.keep(line) }.sort_by { |line| line["id"] }

  def category(name) = owner.accounts.categories.find_by!(kind: "spending", name:)
end
