require "test_helper"

class BillsAheadTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers

  setup do
    travel_to PAYDAY.noon
    add_example_accounts
  end

  test "quarterly and yearly bills are listed for a year, and add up to what one costs" do
    yearly "Example Car Tax", "360", february(3), account: @abroad
    pay @here, "1000", "Example Water", (1..3).map { |back| Date.new(2027, 1, 15) << 3 * back }
    pay @here, "149", "Example Phones", days { |date| date.day == 5 }
    pay @here, "20", "Example Bakery", days(&:monday?)

    assert_equal [["Example Water", "2027-01-15"], ["Example Car Tax", "2027-02-03"], ["Example Water", "2027-04-15"], ["Example Water", "2027-07-15"], ["Example Water", "2027-10-15"]],
      ahead.all.map { |bill| [bill.name, bill.due_on.to_s] }
    assert_equal %w[DKK GBP], ahead.currencies
    assert_equal ["4,000.00kr", "£360.00"], ahead.currencies.map { |currency| ahead.per_year(currency).to_s }
    owner.update!(main_currency: "GBP")
    assert_equal %w[GBP DKK], ahead.currencies
  end

  test "every month has what's due in it, also when that's nothing" do
    yearly "Example Car Tax", "360", february(3)
    yearly "Example Insurance", "100", february(20)
    yearly "Example Passwords", "30", february(20), account: @abroad
    months = ahead.months("DKK")
    assert_equal (0..11).map { |later| Date.new(2026, 12, 1) >> later }, months.map(&:start)
    assert_equal ["0.00kr", "0.00kr", "460.00kr", "0.00kr"], months.first(4).map { |month| month.money.to_s }
    assert_equal ["Example Car Tax", "Example Insurance"], months.third.bills.map(&:name)
  end

  test "the months start with a late one, and go on until the last" do
    yearly "Example Car Tax", "360", february(26)
    travel_to Date.new(2027, 3, 2).noon
    yearly "Example Passwords", "30", Date.new(2028, 3, 1)
    months = ahead.months("DKK")
    assert_equal [february(1), Date.new(2028, 3, 1)], [months.first, months.last].map(&:start)
    assert_equal 14, months.size
  end

  test "the months don't go on to one that could have more in it, when one is late" do
    pay @here, "1000", "Example Water", (1..3).map { |back| Date.new(2026, 12, 28) << 3 * back }
    travel_to january(5).noon
    assert_equal [Date.new(2026, 12, 1), Date.new(2027, 11, 1)], ahead.months("DKK").map(&:start).minmax
  end

  test "one that was paid from another account, or with other words, is there from the next one on" do
    pay @here, "1000", "Example Water", (1..3).map { |back| january(15) << 3 * back }
    yearly "Example Insurance", "3600", february(3)
    travel_to january(21).noon
    pay @pocket, "1050", "Example Water Ltd", january(14)
    pay @here, "50", "Example Insurance fee", january(20)
    assert_equal ["2027-04-15", "2027-07-15", "2027-10-15", "2028-01-15"], ahead.all.select { |bill| bill.name == "Example Water" }.map { |bill| bill.due_on.to_s }
    assert_equal ["Example Insurance"], ahead.soon.map(&:name)

    pay @pocket, "3700", "Example Insurance", january(20)
    assert_empty ahead.soon
    assert_equal Date.new(2028, 2, 3), ahead.all.find { |bill| bill.name == "Example Insurance" }.due_on
  end

  test "two bills with much the same name don't count as each other" do
    yearly "Example Insurance", "1000", january(10)
    yearly "Example Insurance Car", "1000", january(20), account: @pocket
    travel_to january(11).noon
    pay @here, "1000", "Example Insurance", january(10)
    assert_equal [january(20), Date.new(2028, 1, 10)], ahead.all.map(&:due_on)
  end

  test "one that the owner was expecting has been paid once that arrives" do
    yearly "Example Car Tax", "360", january(20)
    expected = owner.expected_payments.create!(name: "Car tax", amount: "360", account: @here, paid_on: PAYDAY)
    assert_equal january(20), ahead.all.sole.due_on
    pay @here, "360", "Example Licences", PAYDAY
    expected.update!(movement: Movement.order(:id).last)
    assert_equal january(20) >> 12, ahead.all.sole.due_on
  end

  test "one that was just paid is there for next year" do
    yearly "Example Car Tax", "360", PAYDAY >> 12
    assert_equal PAYDAY >> 12, ahead.all.sole.due_on
  end

  test "one that's a little late is still there, but it's too late for a heads-up" do
    yearly "Example Car Tax", "360", february(3)
    travel_to february(10).noon
    assert ahead.all.sole.late?
    assert_empty ahead.soon
    pay @here, "360", "Example Car Tax", february(9)
    assert_equal [february(9) >> 12], ahead.all.map(&:due_on)
  end

  test "it expects the most that it has cost lately, and knows what it cost last time" do
    pay @here, "1000", "Example Water", [Date.new(2026, 4, 15), Date.new(2026, 10, 15)]
    pay @here, "1200", "Example Water", Date.new(2026, 7, 15)
    bill = ahead.all.first
    assert_equal ["1,200.00kr", "1,000.00kr"], [bill.money, bill.last.money].map(&:to_s)
  end

  test "one that goes with the seasons is expected to cost what it did at the same time the year before" do
    seasons = %w[3700 5500 3700 2900 3700 6600 4200 3400]
    seasons.each_with_index { |amount, place| pay @here, amount, "Example Gardens", Date.new(2025, 1, 12) >> 3 * place }
    assert_equal ["3,700.00kr", "6,600.00kr", "4,200.00kr", "3,400.00kr"], ahead.all.map { |bill| bill.money.to_s }
    assert_equal Date.new(2026, 1, 12), ahead.all.first.year_before.date
    assert_equal "17,900.00kr", ahead.per_year("DKK").to_s

    # The first may have been paid from another account, so the last is two years after one that was seen.
    travel_to january(14).noon
    pay @pocket, "3800", "Example Gardens", january(13)
    assert_equal ["6,600.00kr", "4,200.00kr", "3,400.00kr", "3,700.00kr"], ahead.all.map { |bill| bill.money.to_s }
  end

  test "one with a new price, or one big surprise, doesn't go with the seasons" do
    {"Example Water" => %w[100 100 100 100 100 100 100 120], "Example Heating" => %w[100 100 100 100 100 100 200 100]}.each do |name, amounts|
      amounts.each_with_index { |amount, place| pay @here, amount, name, Date.new(2025, 1, 12) >> 3 * place }
    end
    assert_equal [["Example Heating", "200.00kr"], ["Example Water", "120.00kr"]], ahead.all.map { |bill| [bill.name, bill.money.to_s] }.uniq
    assert ahead.all.none?(&:year_before)
  end

  test "money moved, money in and closed accounts aren't bills" do
    move @here, @pocket, "500", [february(3) << 12, february(3) << 24]
    earn @here, "500", "Example Bonus", [february(3) << 12, february(3) << 24]
    yearly "Example Car Tax", "360", february(3), account: @abroad
    @abroad.update!(closed_on: Date.current)
    refute ahead.any?
  end

  test "something big that was only paid about a year ago is a maybe, and isn't in the total" do
    pay @here, "149", "Example Phones", days { |date| date.day == 5 }
    {"Example Insurance" => january(20), "Example Long Ago" => Date.new(2026, 12, 20), "Example Far Off" => Date.new(2027, 5, 1)}.each { |name, day| pay @here, "800", name, day << 12 }
    pay @here, "900", "Example Sofa", january(20) << 12, category: "Shopping"
    pay @here, "900", "Example Mystery", january(20) << 12, category: nil
    pay @here, "300", "Example Repairs", [january(20) << 12, Date.new(2026, 9, 1)]

    maybe = ahead.maybes.sole
    assert_equal ["Example Insurance", january(20)], [maybe.name, maybe.due_on]
    refute maybe.sure?
    assert_empty ahead.all
    assert_empty ahead.soon
    assert_equal "0.00kr", ahead.per_year("DKK").to_s
  end

  test "one whose price has changed too much to be sure of is a maybe, and only the biggest few are" do
    pay @here, "149", "Example Phones", days { |date| date.day == 5 }
    pay @here, "400", "Example Insurance", january(20) << 24
    pay @here, "800", "Example Insurance", january(20) << 12
    ("A".."F").each.with_index(1) { |letter, number| pay @here, number.to_s, "Example #{letter}", january(10) << 12 }
    assert_equal ["Example C", "Example D", "Example E", "Example F", "Example Insurance"], ahead.maybes.map(&:name)
  end

  test "a maybe can have been paid as several on one day, but not again since" do
    pay @here, "149", "Example Phones", days { |date| date.day == 5 }
    2.times { pay @here, "400", "Example Insurance", january(20) << 12 }
    assert_equal ["800.00kr", january(20)], [ahead.maybes.sole.money.to_s, ahead.maybes.sole.due_on]
    travel_to january(3).noon
    pay @pocket, "820", "Example Insurance Ltd", january(2)
    assert_empty ahead.maybes
  end

  test "the home page mentions one from six weeks before it's due" do
    yearly "Example Car Tax", "360", february(20)
    {january(8) => false, january(9) => true, february(20) => true, february(21) => false}.each do |day, soon|
      travel_to day.noon
      assert_equal soon, ahead.soon.any?, day.to_s
      assert_equal soon, Overview.new(owner).bills_soon.any?, day.to_s
    end
  end

  test "only the biggest few are mentioned, with the first to come first" do
    {"A" => "1000", "B" => "500", "C" => "99", "D" => "400", "E" => "300"}.each.with_index(10) { |(name, amount), day| yearly "Example #{name}", amount, january(day) }
    yearly "Example Pounds", "90", january(5), account: @abroad
    assert_equal ["Example Pounds", "Example A", "Example B"], ahead.soon.map(&:name)
    assert_equal 6, ahead.all.size
  end

  test "it isn't mentioned if the plan has it" do
    yearly "Example Car Tax", "360", january(20)
    assert ahead.soon.one?
    plan = Plan.start(owner, account_ids: [@here.id], ends_on: january(29))
    assert_empty ahead.soon
    line = plan.lines.find_by!(name: "Example Car Tax")
    line.destroy!
    assert ahead.soon.one?
    plan.lines.create!(kind: "category", name: "Car Tax", account: @here, minor_units: 360_00)
    assert ahead.soon.one?
    plan.lines.create!(kind: "other", name: "Car Tax", account: @here, minor_units: 360_00)
    assert_empty ahead.soon
  end

  test "something else with the same name doesn't hide it, but putting the money aside does" do
    yearly "Example Insurance Car", "4000", january(20)
    plan = Plan.start(owner, account_ids: [@here.id], ends_on: january(29))
    plan.lines.destroy_all
    line = plan.lines.create!(kind: "other", name: "Example Insurance", account: @here, minor_units: 100_00)
    owner.expected_payments.create!(name: "Example Insurance", amount: "50", account: @here, paid_on: PAYDAY)
    assert ahead.soon.one?
    line.update!(kind: "savings", minor_units: 4000_00)
    assert_empty ahead.soon
  end

  test "it isn't mentioned if the owner has said they're expecting it" do
    yearly "Example Car Tax", "360", january(20)
    expected = owner.expected_payments.create!(name: "Car tax", amount: "360", account: @here, paid_on: PAYDAY)
    assert_empty ahead.soon
    expected.remove
    assert ahead.soon.one?
  end

  test "saving is the same every month, with enough to start with for the first bills" do
    assert_nil ahead.saving("DKK")
    earn @here, "20000", "Example Company", working_month_ends
    yearly "Example Car Tax", "1200", february(3)
    # There's one payday before it.
    assert_equal ["100.00kr", "1,100.00kr"], saving("DKK")
    yearly "Example Insurance", "1205", Date.new(2027, 11, 20)
    assert_equal ["201.00kr", "999.00kr"], saving("DKK")
    # Nothing is added together between currencies.
    yearly "Example Passwords", "30", Date.new(2027, 12, 15), account: @abroad
    assert_equal ["£3.00", "£0.00"], saving("GBP")
    assert_equal ["201.00kr", "999.00kr"], saving("DKK")
  end

  test "saving doesn't count a payday that the plan goes past, as nothing goes in until the next one" do
    travel_to Date.new(2026, 12, 29).noon
    pay @here, "300", "Example Water", (1..3).map { |back| january(15) << 3 * back }
    yearly "Example Car Tax", "1200", february(3)
    # Without a regular income, payday is the last working day of a month, and a plan made now skips the one in two days.
    assert_equal ["200.00kr", "1,300.00kr"], saving("DKK")
    plan = Plan.start(owner, account_ids: [@here.id], ends_on: Date.new(2027, 1, 29))
    assert_equal ["200.00kr", "1,300.00kr"], saving("DKK")
    plan.update!(ends_on: february(26))
    assert_equal ["200.00kr", "1,500.00kr"], saving("DKK")
  end

  test "putting that much aside is always enough, and no more than it has to be to start with" do
    earn @here, "20000", "Example Company", working_month_ends
    yearly "Example Car Tax", "3600", february(3)
    yearly "Example Insurance", "2500", Date.new(2027, 6, 30)
    pay @here, "1000", "Example Water", (1..3).map { |back| january(15) << 3 * back }
    saving = ahead.saving("DKK")
    paydays = RegularPayments.paydays(owner, from: RegularPayments.next_payday(owner), to: PAYDAY >> 12)
    left = ahead.all.map do |bill|
      saving.to_start_with.minor_units + saving.per_month.minor_units * paydays.count { |day| day < bill.due_on } - ahead.all.select { |other| other.due_on <= bill.due_on }.sum { |other| other.money.minor_units }
    end
    assert_equal 0, left.min
  end

  private

  def saving(currency) = ahead.saving(currency).then { |saving| [saving.per_month.to_s, saving.to_start_with.to_s] }

  def january(day) = Date.new(2027, 1, day)

  def february(day) = Date.new(2027, 2, day)

  # Paid in each of the two years before it's due.
  def yearly(name, amount, due_on, account: @here) = pay(account, amount, name, [due_on << 24, due_on << 12])

  def ahead = BillsAhead.new(User.find(owner.id))
end
