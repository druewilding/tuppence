require "test_helper"

class PlanAheadTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers

  setup do
    travel_to PAYDAY.noon
    @here = add_account("Here", opened_on: Date.new(2024, 12, 1), starting_balance: "1000")
    @pocket = add_account("Pocket", opened_on: Date.new(2024, 12, 1), starting_balance: "100")
    @plan = Plan.start(owner, account_ids: [@here.id, @pocket.id], ends_on: Date.new(2027, 1, 29))
    @plan.lines.destroy_all
  end

  test "there's nothing to say while there's enough, even if it's all used" do
    line "bill", "Example Union", "600", january(5)
    line "bill", "Example Phones", "400", january(14)
    assert_empty short
  end

  test "money that comes after a bill is too late, though the plan fits" do
    line "bill", "Example Union", "1200", january(5)
    line "other", "Money back", "-500", january(6)
    assert_equal 300_00, @plan.reload.left(@here).minor_units
    first = short.sole
    assert_equal [@here, january(5), 200_00, ["Example Union"], 500_00], [first.account, first.date, first.money.minor_units, first.names, first.waiting.minor_units]
    assert first.waiting_is_enough?
    assert_not first.worse_later?
  end

  test "money that comes the day before is in time, but not on the same day" do
    line "bill", "Example Union", "1200", january(5)
    back = line("other", "Money back", "-500", january(4))
    assert_empty short
    back.update!(due_on: january(5))
    assert_equal january(5), short.sole.date
  end

  test "money without a day, or that's late, isn't coming until it's here" do
    line "bill", "Example Union", "1200", january(14)
    back = line("other", "Money back", "-500")
    assert_equal 500_00, short.sole.waiting.minor_units
    back.update!(due_on: january(3))
    assert_empty short
    travel_to january(4).noon
    assert_equal [january(14), 500_00], short.sole.then { |some| [some.date, some.waiting.minor_units] }
    earn @here, "500", "Money back", january(4)
    assert_empty short
  end

  test "it says when it's short by the most, and everything that's due on the first day" do
    line "bill", "Example Union", "700", january(5)
    line "bill", "Example Phones", "400", january(5)
    line "bill", "Example Power", "300", january(20)
    line "other", "Money back", "-50", january(25)
    first = short.sole
    assert_equal [january(5), 100_00, january(20), 400_00], [first.date, first.money.minor_units, first.worst_on, first.worst.minor_units]
    assert_equal ["Example Phones", "Example Union"], first.names.sort
    assert first.worse_later?
    assert_not first.waiting_is_enough?
  end

  test "what's on its way isn't enough if the worst day already counts it" do
    line "bill", "Example Union", "1200", january(5)
    line "other", "Money back", "-250", january(10)
    power = line("bill", "Example Power", "270", january(20))
    assert_equal [200_00, 220_00, 250_00, false], short.sole.then { |some| [some.money.minor_units, some.worst.minor_units, some.waiting.minor_units, some.waiting_is_enough?] }
    power.update!(amount: "50")
    assert short.sole.waiting_is_enough?
  end

  test "anything after payday is for the next plan" do
    line "other", "Example Insurance", "1200", Date.new(2027, 2, 5)
    line "other", "Money back", "-500"
    assert_empty short
    line "bill", "Example Union", "1100", january(29)
    assert_equal [january(29), 100_00], short.sole.then { |some| [some.worst_on, some.worst.minor_units] }
  end

  test "a bill that's late can still be taken today, and one that's paid can't" do
    union = line("bill", "Example Union", "1200", january(2))
    travel_to january(8).noon
    assert_equal january(8), short.sole.date
    union.update!(paid: true)
    assert_empty short
  end

  test "only what has a day counts, without everyday spending" do
    line "other", "Haircut", "5000"
    line "category", "Eating out", "5000", category: owner.accounts.categories.find_by!(name: "Eating out")
    line "buffer", "Buffer", "5000"
    assert_empty short
  end

  test "a transfer leaves one account and arrives in the other" do
    line "bill", "Example Gym", "300", january(10), account: @pocket
    move = line("transfer", "To Pocket", "250", january(12), to_account: @pocket)
    assert_equal [[@pocket, 200_00, 250_00]], short.map { |some| [some.account, some.money.minor_units, some.waiting.minor_units] }
    move.update!(due_on: january(9))
    assert_empty short
    move.update!(amount: "1100")
    assert_equal [@here], short.map(&:account)
  end

  test "something weekly or monthly is paid on its own days, and otherwise it could be each week" do
    line "transfer", "Pocket money", "300", january(1), times: 5, repeats: true
    assert_equal [january(22), 200_00, january(29), 500_00], short.sole.then { |some| [some.date, some.money.minor_units, some.worst_on, some.worst.minor_units] }
    travel_to january(9).noon
    pay @here, "300", "Pocket money", [january(1), january(8)]
    assert_equal january(22), short.sole.date

    @plan.lines.destroy_all
    line "other", "Lessons", "300", january(9), times: 2
    assert_equal [january(16), 200_00], short.sole.then { |some| [some.date, some.money.minor_units] }

    @plan.update!(ends_on: Date.new(2027, 3, 20))
    @plan.lines.destroy_all
    line "bill", "Example Rent", "150", january(10), times: 3
    assert_equal [Date.new(2027, 3, 10), 50_00], short.sole.then { |some| [some.date, some.money.minor_units] }
  end

  test "a payment that's known to be weekly stays weekly, whatever payday is" do
    pay @here, "10", "Example Club", days { |date| date.wday == 5 && date > PAYDAY - 60 }
    club = line("bill", "Example Club", "600", january(1), times: 2, regular_key: "example club")
    @plan.update!(ends_on: Date.new(2027, 2, 15))
    assert_equal january(8), short.sole.date
    club.update!(regular_key: nil)
    assert_equal Date.new(2027, 2, 1), short.sole.date
  end

  test "what's left over from the last plan can all be taken now, if it's been long enough" do
    line "other", "Lessons", "600", Date.new(2026, 12, 1), times: 2
    line "other", "Money back", "-300", january(15)
    assert_equal [PAYDAY, 200_00], short.sole.then { |some| [some.date, some.money.minor_units] }
  end

  test "money that arrives several times isn't counted on too soon" do
    line "bill", "Example Union", "1200", january(20)
    line "other", "Money back", "-200", january(9), times: 2
    assert_empty short
    Plan.find(@plan.id).lines.find_by!(name: "Example Union").update!(amount: "1300")
    assert_equal [january(20), 100_00], short.sole.then { |some| [some.date, some.money.minor_units] }
  end

  test "without the days of expected payments, they've left already" do
    owner.expected_payments.create!(name: "Example Vet", amount: "1300", account: @here, paid_on: january(3))
    assert_equal january(3), short.sole.date
    assert_nil without_expected_days
    line "bill", "Example Union", "50", january(14)
    assert_equal [january(14), 350_00, ["Example Union"]], without_expected_days.then { |some| [some.date, some.money.minor_units, some.names] }
  end

  test "what the owner says they've spent leaves too, once" do
    line "bill", "Example Union", "900", january(14)
    owner.expected_payments.create!(name: "Example Vet", amount: "300", account: @here, paid_on: january(3))
    assert_equal [january(14), 200_00], short.sole.then { |some| [some.date, some.money.minor_units] }
    owner.expected_payments.create!(name: "Example Union", amount: "900", account: @here, paid_on: january(3))
    assert_equal [january(3), 200_00], short.sole.then { |some| [some.date, some.worst.minor_units] }
  end

  test "the soonest comes first" do
    line "bill", "Example Union", "1200", january(14)
    line "bill", "Example Gym", "200", january(5), account: @pocket
    assert_equal [@pocket, @here], short.map(&:account)
  end

  test "owing money is fine on a credit card, and a plan that's over has nothing to warn about" do
    line "bill", "Example Union", "1200", january(14)
    @here.update!(kind: "credit_card")
    assert_empty short
    @here.update!(kind: "current")
    assert_not_empty short
    travel_to january(30).noon
    assert_empty short
  end

  private

  def january(day) = Date.new(2027, 1, day)

  def line(kind, name, amount, due_on = nil, account: @here, **) = @plan.lines.create!(kind:, name:, amount:, account:, due_on:, **)

  def without_expected_days = SafeToSpend.new(User.find(owner.id), expected_days: false).lines.find { |some| some.account == @here }.ahead

  def short
    plan = Plan.find(@plan.id)
    PlanAhead.short(plan, plan.ordered_accounts.map { |account| PlanSummary.new(plan, account) })
  end
end
