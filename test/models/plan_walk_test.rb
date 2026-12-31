require "test_helper"

class PlanWalkTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers

  setup do
    travel_to PAYDAY.noon
    @here = add_account("Here", opened_on: Date.new(2024, 12, 1), starting_balance: "10000")
    @saving = add_account("Rainy day", kind: "savings", opened_on: Date.new(2024, 12, 1))
    @plan = Plan.start(owner, account_ids: [@here.id], ends_on: Date.new(2027, 1, 29))
    @plan.lines.destroy_all
    line("bill", "Example Phone", "200", due_on: Date.new(2027, 1, 2))
    line("bill", "Example Union", "1000", due_on: Date.new(2027, 1, 14))
    line("other", "Dentist", "300", due_on: Date.new(2027, 1, 15))
    line("other", "Haircut", "150")
    line("category", "Eating out", "800", category: owner.accounts.categories.find_by!(name: "Eating out"))
  end

  test "Tuppence walks from the start to payday, and waits there" do
    assert_equal PlanWalk::FROM, walk.today
    travel_to Date.new(2027, 1, 14).noon
    assert_equal 50, walk.today
    [Date.new(2027, 1, 29), Date.new(2027, 3, 1)].each do |date|
      travel_to date.noon
      assert_equal PlanWalk::TO, walk.today
    end
  end

  test "there's a flag for each day something is paid, which days close together share" do
    assert_equal [[["Example Phone"], 1], [["Example Union", "Dentist"], 2]], flags
    travel_to Date.new(2027, 1, 8).noon
    # It's on the day it was paid, rather than the day it was due.
    pay(@here, "200", "Example Phone", Date.new(2027, 1, 7))
    phone = walk.flags.first
    assert phone.done?
    assert_equal Date.new(2027, 1, 7), phone.stops.sole.date
    assert_equal [1, 4], [walk.payments_done, walk.payments.size]
  end

  test "something that's paid several times has a flag for each time it was, and is only next until the first" do
    @plan.lines.destroy_all
    line("other", "Example Lessons", "100", due_on: Date.new(2027, 1, 2), times: 3)
    assert_equal "Example Lessons", walk.next_payment.name
    travel_to Date.new(2027, 1, 12).noon
    pay(@here, "100", "Example Lessons", [Date.new(2027, 1, 2), Date.new(2027, 1, 10)])
    assert_equal [[["Example Lessons"], 0]] * 2, flags
    assert_nil walk.next_payment
    assert_equal [0, 1], [walk.payments_done, walk.payments.size]
  end

  test "what's next is the first that hasn't been paid and has a day" do
    assert_equal "Example Phone", walk.next_payment.name
    @plan.lines.where(name: "Example Phone").update_all(paid: true)
    assert_equal "Example Union", walk.next_payment.name
    @plan.lines.where.not(due_on: nil).update_all(paid: true)
    assert_nil walk.next_payment
  end

  test "everyday spending is what's left of it, and savings are what has gone there" do
    line("savings", "Savings", "600")
    regular = line("transfer", "To Rainy day", "400", regular_key: "to:#{@saving.id}", repeats: true)
    travel_to Date.new(2027, 1, 5).noon
    pay(@here, "300", "Example Café", Date.current, category: "Eating out")
    assert_equal [[300_00, 500_00, 800_00]], amounts(walk.everyday)
    assert_equal [[0, 1000_00, 1000_00]], amounts(walk.savings)

    move(@here, @saving, "400", Date.current)
    assert_equal [[400_00, 600_00, 1000_00]], amounts(walk.savings)
    # The same if the owner says so, before Tuppence has seen it.
    owner.movements.where(kind: "transfer").destroy_all
    regular.update!(paid: true)
    assert_equal [[400_00, 600_00, 1000_00]], amounts(walk.savings)
  end

  test "something that's only expected hasn't been paid yet" do
    @plan.lines.where.not(name: "Dentist").destroy_all
    travel_to Date.new(2027, 1, 5).noon
    expected = expect("Dentist", "320", Date.new(2027, 1, 12))
    assert_equal [[["Dentist"], 1]], flags
    assert_equal Date.new(2027, 1, 12), walk.flags.sole.stops.sole.date
    assert_equal [0, 1], [walk.payments_done, walk.payments.size]
    assert_not walk.all_paid?
    assert_equal ["Dentist", 320_00, Date.new(2027, 1, 12)], walk.next_payment.then { |some| [some.name, some.money.minor_units, some.date] }

    # Its payment has arrived.
    expected.destroy!
    pay(@here, "320", "Dentist", Date.current)
    assert_equal [[["Dentist"], 0]], flags
    assert_equal [1, 1], [walk.payments_done, walk.payments.size]
    assert_nil walk.next_payment
  end

  test "savings that are only expected haven't moved" do
    line("transfer", "To Rainy day", "400", regular_key: "to:#{@saving.id}", repeats: true)
    travel_to Date.new(2027, 1, 5).noon
    expect("Rainy day", "400", Date.new(2027, 1, 7))
    assert_equal [[0, 400_00, 400_00]], amounts(walk.savings)
  end

  test "the ground is under everyone's feet" do
    assert_match(/\AM0 [\d.]+L.*L100 [\d.]+\z/, walk.ground)
    assert_includes walk.ground(PlanWalk::FROM, 33.3), "L33.3 #{walk.down(33.3)}"
  end

  private

  def line(kind, name, amount, **) = @plan.lines.create!(kind:, name:, amount:, account: @here, **)

  def expect(name, amount, paid_on) = owner.expected_payments.create!(account: @here, name:, amount:, paid_on:)

  def walk
    @plan.reload
    PlanWalk.new(@plan, @plan.ordered_accounts.map { |account| PlanSummary.new(@plan, account) })
  end

  def flags = walk.flags.map { |flag| [flag.stops.map(&:name), flag.waiting] }

  def amounts(pots) = pots.map { |pot| [pot.used, pot.left, pot.planned].map(&:minor_units) }
end
