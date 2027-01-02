require "test_helper"

# From one plan to the next: what January hasn't finished by payday has to be somewhere in February, once.
class PaydayTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers

  JANUARY = Date.new(2027, 1, 29)
  FEBRUARY = Date.new(2027, 2, 26)

  setup do
    travel_to PAYDAY.noon
    add_example_accounts
  end

  test "the next plan starts on payday, with the same accounts, until the payday after" do
    earn(@here, "30000", "Example Work", working_month_ends)
    january = plan_until(JANUARY)
    travel_to JANUARY.noon
    earn(@here, "30000", "Example Work", JANUARY)
    assert_equal [[@here], FEBRUARY], Plan.suggested_start(owner).then { |start| [start.accounts, start.ends_on] }
    assert_equal january, owner.current_plan
    assert_equal plan_until(FEBRUARY), owner.current_plan
  end

  test "regular payments that are a little late are in the next plan, and ticked off there" do
    pay(@here, "400", "Example Power", days { |date| date.day == 27 })
    move(@here, @pocket, "1500", days(&:friday?))
    plan_until(JANUARY)
    travel_to Date.new(2027, 1, 28).noon
    move(@here, @pocket, "1500", (Date.new(2027, 1, 1)..Date.new(2027, 1, 22)).select(&:friday?))
    travel_to JANUARY.noon
    february = plan_until(FEBRUARY)
    power, pocket = february.lines.find_by!(kind: "bill"), february.lines.find_by!(kind: "transfer")
    assert_equal [Date.new(2027, 1, 27), JANUARY], [power, pocket].map(&:due_on)
    assert_equal 5, pocket.times

    travel_to 1.day.from_now
    pay(@here, "400", "Example Power", Date.new(2027, 1, 28))
    move(@here, @pocket, "1500", JANUARY)
    assert_equal [0, 6000_00], [power, pocket].map { |line| still(february, line) }
  end

  test "money that was spent before payday stays kept back, without using up the next plan" do
    plan_until(JANUARY)
    travel_to JANUARY.noon
    shop = expect("Netto", "500", JANUARY - 2, category: "Groceries")
    vet = expect("Example Vet", "300", JANUARY - 1)
    balance = Plan.last.balance(@here).minor_units
    travel 1.minute
    february = plan_until(FEBRUARY)
    groceries = february.lines.create!(kind: "category", name: "Groceries", category: category("Groceries"), account: @here, minor_units: 1000_00)
    unexpected = february.lines.find_by!(kind: "unexpected").tap { |line| line.update!(minor_units: 600_00) }
    sums = -> { [fresh(february).left(@here).minor_units, safe, still(february, groceries), still(february, unexpected)] }
    before = [balance - 800_00 - 1600_00, balance - 800_00 - 1600_00, 1000_00, 600_00]
    assert_equal before, sums.call

    # Nothing changes when they arrive, even if the bank says another day.
    travel_to 2.days.from_now
    pay(@here, "500", "Netto", JANUARY, category: "Groceries")
    assert shop.tick_off(owner.movements.order(:id).last)
    pay(@here, "300", "Example Vet", JANUARY - 1, category: nil)
    assert vet.tick_off(owner.movements.order(:id).last)
    assert_equal before, sums.call

    # What's spent from now on does.
    expect("Netto", "200", Date.current, category: "Groceries")
    assert_equal 800_00, sums.call.third

    # It was in January's, so it isn't spending that February had nothing for.
    travel_to FEBRUARY + 1
    unexpected.update!(minor_units: 0)
    assert_equal 0, fresh(february).progress.unplanned(@here).minor_units
  end

  test "an expected payment for a late bill still ticks it off" do
    pay(@here, "400", "Example Power", days { |date| date.day == 27 })
    plan_until(JANUARY)
    travel_to JANUARY.noon
    expect("Example Power", "400", JANUARY - 2)
    travel 1.minute
    february = plan_until(FEBRUARY)
    assert_equal 0, still(february, february.lines.find_by!(kind: "bill"))
    assert_equal february.balance(@here).minor_units - 400_00, february.left(@here).minor_units
  end

  test "one-offs that weren't paid are asked about, and the rest aren't" do
    january = plan_until(JANUARY)
    add(january, "Dentist" => "1200", "Haircut" => "350", "Passport" => "900", "Garden" => "700", "Refund" => "-250")
    january.lines.find_by!(name: "Garden").update!(paid: true)
    travel_to Date.new(2027, 1, 12).noon
    pay(@here, "350", "Haircut", Date.current)
    travel_to JANUARY.noon
    expect("Passport office", "900", JANUARY)
    travel 1.minute
    february = plan_until(FEBRUARY)
    assert_equal [["Dentist", 1200_00, "In your last plan, and I haven't seen it paid"]], left_over(february).map { |some| [some.name, some.money.minor_units, some.why] }

    left = february.left(@here).minor_units
    assert PlanSuggestions.new(fresh(february)).accept(left_over(february).sole.key)
    assert_empty left_over(february)
    assert_equal left - 1200_00, fresh(february).left(@here).minor_units
    # Its payment ticks it off, even if it's from before payday.
    travel_to 1.day.from_now
    pay(@here, "1200", "Dentist", JANUARY - 1, category: "Health")
    assert_equal left - 1200_00, fresh(february).left(@here).minor_units
    assert_predicate fresh(february).progress.leaving(february.lines.find_by!(name: "Dentist")), :seen?
  end

  test "it stops asking once one is paid, whenever that is" do
    add(plan_until(JANUARY), "Dentist" => "1200", "Passport" => "900", "Garden" => "700")
    # The next plan is a few days late.
    travel_to (JANUARY + 3).noon
    pay(@here, "1200", "Dentist", JANUARY + 2)
    travel 1.minute
    february = plan_until(FEBRUARY)
    assert_equal %w[Passport Garden], left_over(february).map(&:name)
    travel_to 1.day.from_now
    pay(@here, "900", "Passport", Date.current)
    pay(@here, "700", "Garden", JANUARY)
    assert_empty left_over(february)
  end

  test "it only asks about the plan before, and not if that was long ago" do
    january = plan_until(JANUARY)
    add(january, "Dentist" => "1200")
    travel_to JANUARY.noon
    february = plan_until(FEBRUARY)
    # January's is still there until the end of the day.
    add(february, "Roof" => "800")
    assert_empty left_over(january)
    travel_to FEBRUARY.noon
    assert_equal ["Roof"], left_over(plan_until(Date.new(2027, 3, 31))).map(&:name)
    owner.plans.newest_first.first.destroy!
    travel_to (FEBRUARY + 60).noon
    assert_empty left_over(plan_until(FEBRUARY + 90))
  end

  test "something paid several times is asked about for as many as are left" do
    january = plan_until(JANUARY)
    january.lines.create!(kind: "other", name: "Piano lesson", account: @here, minor_units: 100_00, times: 4, repeats: true)
    travel_to Date.new(2027, 1, 12).noon
    pay(@here, "100", "Piano lesson", Date.current)
    travel_to JANUARY.noon
    february = plan_until(FEBRUARY)
    assert_equal [[100_00, 300_00, 3, "3 × 100.00kr in your last plan that I haven't seen paid"]], left_over(february).map { |some| [some.money.minor_units, some.total.minor_units, some.times, some.why] }
    travel_to 1.day.from_now
    pay(@here, "100", "Piano lesson", Date.current)
    assert_equal [2], left_over(february).map(&:times)

    assert PlanSuggestions.new(fresh(february)).accept(left_over(february).sole.key)
    lessons = february.lines.find_by!(kind: "other")
    assert_equal [3, true, 200_00], [lessons.times, lessons.repeats, still(february, lessons)]
    pay(@here, "100", "Piano lesson", Date.current)
    assert_equal 100_00, still(february, lessons)
    assert_empty left_over(february)
  end

  test "it knows a payment by what the owner called it, whatever the bank does" do
    add(plan_until(JANUARY), "Dentist" => "1200", "Passport" => "900")
    travel_to Date.new(2027, 1, 28).noon
    dentist, passport = expect("Dentist", "1200", Date.current), expect("Passport", "900", Date.current)
    travel_to JANUARY.noon
    february = plan_until(FEBRUARY)
    add(february, "Passport" => "900")
    february.lines.find_by!(kind: "unexpected").update!(minor_units: 1500_00)
    assert_empty left_over(february)
    before = [fresh(february).left(@here).minor_units, safe]
    line = february.lines.find_by!(name: "Passport")
    assert_equal 0, still(february, line)

    travel_to Date.new(2027, 2, 1).noon
    {"TANDLAEGE HANSEN" => [dentist, "1200"], "BORGERSERVICE" => [passport, "900"]}.each do |name, (expected, amount)|
      pay(@here, amount, name, Date.current, category: nil)
      assert expected.tick_off(owner.movements.order(:id).last)
    end
    assert_empty left_over(february)
    assert_equal [0, *before], [still(february, line), fresh(february).left(@here).minor_units, safe]
  end

  test "a bill that was missed is asked about, even though the next one is here" do
    pay(@here, "5000", "Example Rent", days { |date| date.day == 10 })
    plan_until(JANUARY)
    travel_to JANUARY.noon
    february = plan_until(FEBRUARY)
    assert_equal [Date.new(2027, 2, 10), 1], february.lines.find_by!(kind: "bill").then { |line| [line.due_on, line.times] }
    assert_equal [["Example Rent", 1, Date.new(2027, 1, 10)]], left_over(february).map { |some| [some.name, some.times, some.due_on] }

    # One of the two is paid, so one is still left.
    travel_to Date.new(2027, 2, 10).noon
    pay(@here, "5000", "Example Rent", Date.current)
    assert_equal 1, left_over(february).size
    pay(@here, "5000", "Example Rent", Date.current)
    assert_empty left_over(february)
  end

  test "a one-off isn't the regular payment with the same name" do
    pay(@here, "250", "Example Gym", days { |date| date.day == 10 })
    add(plan_until(JANUARY), "Example Gym" => "900")
    travel_to Date.new(2027, 1, 10).noon
    pay(@here, "250", "Example Gym", Date.current)
    travel_to JANUARY.noon
    assert_equal [900_00], left_over(plan_until(FEBRUARY)).map { |some| some.money.minor_units }
  end

  test "the rest of a transfer that was partly sent is asked about until that's sent too" do
    both = [@here.id, @pocket.id]
    january = Plan.start(owner, account_ids: both, ends_on: JANUARY)
    january.lines.create!(kind: "other", name: "New bike", account: @here, to_account: @pocket, minor_units: 1000_00)
    travel_to Date.new(2027, 1, 12).noon
    move(@here, @pocket, "700", Date.current)
    travel_to JANUARY.noon
    february = Plan.start(owner, account_ids: both, ends_on: FEBRUARY)
    assert_equal [["New bike", 300_00, @pocket]], left_over(february).map { |some| [some.name, some.money.minor_units, some.to_account] }
    travel_to 1.day.from_now
    move(@here, @pocket, "100", Date.current)
    assert_equal 200_00, left_over(february).sole.money.minor_units
    february.try_out do
      PlanSuggestions.new(fresh(february)).accept(left_over(february).sole.key)
      assert_equal 200_00, still(february, february.lines.find_by!(name: "New bike"))
    end
    move(@here, @pocket, "200", Date.current)
    assert_empty left_over(february)
  end

  test "money for an account with another currency still arrives there" do
    both = [@here.id, @abroad.id]
    january = Plan.start(owner, account_ids: both, ends_on: JANUARY)
    january.lines.create!(kind: "other", name: "Trip money", account: @here, to_account: @abroad, minor_units: 900_00, arriving_minor_units: 100_00)
    travel_to JANUARY.noon
    february = Plan.start(owner, account_ids: both, ends_on: FEBRUARY)
    PlanSuggestions.new(february).accept(left_over(february).sole.key)
    assert_equal [900_00, 100_00, @abroad], february.reload.lines.find_by!(name: "Trip money").then { |line| [line.minor_units, line.arriving_minor_units, line.to_account] }
    assert_equal february.balance(@abroad).minor_units + 100_00, fresh(february).left(@abroad).minor_units

    # Without that account, the line can find it again if it joins.
    february.destroy!
    february = plan_until(FEBRUARY)
    PlanSuggestions.new(february).accept(left_over(february).sole.key)
    assert february.reload.add_account(@abroad.id)
    assert_equal [@abroad, 100_00], february.lines.find_by!(name: "Trip money").then { |line| [line.to_account, line.arriving_minor_units] }
  end

  test "spending from just before payday is in the plan it was for, and only there" do
    january = plan_until(JANUARY)
    groceries = january.lines.create!(kind: "category", name: "Groceries", category: category("Groceries"), account: @here, minor_units: 1000_00)
    travel_to Date.new(2027, 1, 27).noon
    shop = expect("Netto", "500", Date.current, category: "Groceries")
    travel_to JANUARY.noon
    february = plan_until(FEBRUARY)
    travel_to Date.new(2027, 2, 1).noon
    pay(@here, "500", "Netto", Date.current, category: "Groceries")
    assert shop.tick_off(owner.movements.order(:id).last)
    assert_equal 500_00, still(january, groceries)
    travel_to FEBRUARY + 1
    assert_equal [0, 0], [january, february].map { |plan| fresh(plan).progress.unplanned(@here).minor_units }
  end

  private

  def plan_until(day) = Plan.start(owner, account_ids: [@here.id], ends_on: day)

  def fresh(plan) = Plan.find(plan.id)

  def still(plan, line) = fresh(plan).then { |some| some.progress.leaving(some.lines.find(line.id)).still.minor_units }

  def safe = SafeToSpend.new(User.find(owner.id)).lines.find { |line| line.account == @here }.amount.minor_units

  def left_over(plan) = PlanSuggestions.new(fresh(plan)).forgotten

  def category(name) = owner.accounts.categories.find_by!(kind: "spending", name:)

  def expect(name, amount, paid_on, category: nil)
    owner.expected_payments.create!(name:, amount:, paid_on:, account: @here, category: (category(category) if category))
  end

  def add(plan, things)
    things.each { |name, amount| assert plan.revise(ends_on: plan.ends_on, added: {name:, amount:, account_id: @here.id}) }
  end
end
