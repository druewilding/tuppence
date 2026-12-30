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
