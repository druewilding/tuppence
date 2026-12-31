require "test_helper"

class RegularPaymentsTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers

  JANUARY = Date.new(2027, 1, 29)

  setup do
    travel_to PAYDAY.noon
    add_example_accounts
  end

  test "a monthly bill is due a month after the last one" do
    pay(@here, "149", "Example Phones", days { |date| date.day == 5 })
    assert_equal ["Example Phones", "month", "149.00kr"], found.then { |some| [some.name, some.rhythm.name, some.money.to_s] }
    assert_equal [Date.new(2027, 1, 5)], found.due(JANUARY)
  end

  test "one at the end of each month is due on the last working day" do
    pay(@here, "6000", "Example Loan", working_month_ends)
    assert_equal [JANUARY], found.due(JANUARY)
  end

  test "extra pocket money now and then doesn't hide the usual amount" do
    fridays = days(until_day: PAYDAY - 7, &:friday?)
    move(@here, @pocket, "1000", fridays.select { |date| date < Date.new(2026, 3, 1) })
    move(@here, @pocket, "1500", fridays.select { |date| date >= Date.new(2026, 3, 1) })
    move(@here, @pocket, "400", days { |date| [3, 17].include?(date.day) })
    move(@here, @pocket, "250", fridays.last)
    regular = found
    assert_equal ["week", "1,500.00kr"], [regular.rhythm.name, regular.money.to_s]
    assert_equal 5, regular.due(JANUARY).size
  end

  test "one Friday's extra isn't expected every Friday" do
    fridays = days(until_day: PAYDAY - 5, &:friday?)
    move(@here, @pocket, "1500", fridays)
    move(@here, @pocket, "600", fridays.last)
    assert_equal ["1,500.00kr", 5], [found.money.to_s, found.due(JANUARY).size]
  end

  test "some weeks off, or a different amount than last year, don't matter" do
    fridays = days(until_day: PAYDAY - 5, &:friday?)
    move(@here, @pocket, "700", fridays.first(70))
    move(@here, @pocket, "1500", fridays.drop(70).reject { |date| [2, 5, 8].include?(fridays.reverse.index(date)) })
    assert_equal ["1,500.00kr", 5], [found.money.to_s, found.due(JANUARY).size]
  end

  test "buying the same small thing twice a year apart isn't a bill" do
    [2025, 2026].each { |year| pay(@here, "30", "Example Bus", Date.new(year, 1, 12)) }
    pay(@here, "180", "Example Bus", [Date.new(2026, 5, 3), Date.new(2026, 5, 20)])
    assert_nil found
  end

  test "one on the same day near the end of each month keeps its day" do
    pay(@here, "100", "Example Club", [Date.new(2026, 10, 28), Date.new(2026, 11, 28), Date.new(2026, 12, 28)])
    assert_equal [Date.new(2027, 1, 28)], found.due(Date.new(2027, 1, 28))
  end

  test "two on the same day count as one" do
    move(@here, @pocket, "1000", days { |date| date.day == 1 })
    move(@here, @pocket, "500", days { |date| date.day == 1 })
    assert_equal ["month", "1,500.00kr", 2], [found.rhythm.name, found.money.to_s, found.latest.movement_ids.size]
  end

  test "going back to a shop after a year isn't a yearly bill" do
    pay(@here, "900", "Example Shop", Date.new(2025, 1, 10))
    pay(@here, "50", "Example Shop", Date.new(2026, 1, 12))
    assert_nil found
  end

  test "pocket money each Friday is due every Friday, payday too, even after a bank holiday" do
    move(@here, @pocket, "1500", days(until_day: PAYDAY - 7, &:friday?))
    move(@here, @pocket, "1500", Date.new(2026, 12, 28))
    assert_equal "To Pocket", found.name
    assert_equal [1, 8, 15, 22, 29].map { |day| Date.new(2027, 1, day) }, found.due(JANUARY)
  end

  test "quarterly and yearly ones are found too" do
    pay(@here, "1200", "Example Clinic", [Date.new(2026, 4, 9), Date.new(2026, 7, 9), Date.new(2026, 10, 9)])
    assert_equal ["quarter", [Date.new(2027, 1, 9)]], [found.rhythm.name, found.due(JANUARY)]

    pay(@abroad, "240", "Example Car Tax", Date.new(2025, 2, 9))
    pay(@abroad, "250", "Example Car Tax", Date.new(2026, 2, 9))
    yearly = found(@abroad)
    assert_equal ["year", [], [Date.new(2027, 2, 9)]], [yearly.rhythm.name, yearly.due(JANUARY), yearly.due(JANUARY + 14)]
  end

  test "it stops once it hasn't been paid for a while" do
    pay(@here, "600", "Example Bikes", days(until_day: Date.new(2026, 9, 20)) { |date| date.day == 4 })
    assert_nil found
  end

  test "shopping isn't regular, but electricity is, at the most it has cost lately" do
    shops = Random.new(1)
    pay(@here, "80", "Example Shop", days { shops.rand(9).zero? })
    assert_nil found

    [900, 1100, 700, 1300, 1900, 800, 1000].each_with_index { |amount, back| pay(@here, amount.to_s, "Example Energy", (PAYDAY - 29) << back) }
    assert_equal "1,100.00kr", found.money.to_s
  end

  test "payday comes from the biggest regular income, and leaves out one that's almost here" do
    earn(@here, "30000", "Example Company", working_month_ends)
    earn(@here, "10", "Interest", days { |date| date.day == 12 })
    assert_equal JANUARY, RegularPayments.next_payday(owner)
    assert_equal Date.new(2027, 2, 26), RegularPayments.next_payday(owner, today: Date.new(2027, 1, 27))
  end

  test "without any income, payday is the last working day of a month" do
    assert_equal JANUARY, RegularPayments.next_payday(owner)
  end

  test "it stays quick, as it never loads the payments themselves" do
    pay(@here, "149", "Example Phones", days { |date| date.day == 5 })
    loaded = []
    ActiveSupport::Notifications.subscribed(->(event) { loaded << event.payload[:class_name] }, "instantiation.active_record") do
      assert_equal "Example Phones", RegularPayments.new(owner, [@here]).all.sole.name
    end
    assert_empty loaded & %w[Movement Entry BankTransaction]
  end

  private

  def found(account = @here) = RegularPayments.new(owner, [account]).all.then { |all| all.empty? ? nil : all.sole }
end
