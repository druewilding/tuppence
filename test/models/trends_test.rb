require "test_helper"

class TrendsTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers

  setup do
    travel_to Time.zone.local(2026, 12, 16, 12)
    @account = add_account(opened_on: Date.new(2025, 1, 1))
  end

  test "usual is the middle of the six months before, so one big month doesn't change it" do
    [90, 100, 110, 100, 5000, 100].each.with_index(5) { |amount, month| spend amount, "Groceries", month }
    spend 150, "Groceries", 11
    spend 9999, "Groceries", 12
    change = trends.more.sole
    assert_equal ["Groceries", "150.00kr", "100.00kr", "50.00kr"], [change.category.name, *[change.money, change.usual, change.difference].map(&:to_s)]
    assert_empty trends.less
    assert_equal "100.00kr", trends.altogether.usual.to_s
  end

  test "something paid once a year isn't usual, and last year's is there to compare with" do
    (5..11).each { |month| spend 1000, "Groceries", month }
    spend 400, "Presents", 11
    spend 300, "Presents", 11, year: 2025
    change = trends.more.sole
    assert_equal ["Presents", true, "300.00kr", "400.00kr"], [change.category.name, change.usual.zero?, change.last_year.to_s, change.biggest.money.to_s]
    assert_empty trends.less
  end

  test "small differences don't count, on their own or beside everything else" do
    (5..10).each { |month| {"Home" => 10_000, "Groceries" => 1000, "Fun" => 10}.each { |name, amount| spend amount, name, month } }
    {"Home" => 10_300, "Groceries" => 1200, "Fun" => 60}.each { |name, amount| spend amount, name, 11 }
    assert_equal ["Groceries"], trends.more.map { |change| change.category.name }
    assert_empty trends.less
  end

  test "refunds come off, and a category with nothing in it went down" do
    (5..10).each { |month| spend 500, "Fun", month }
    (5..11).each { |month| spend 800, "Shopping", month }
    add_movement("income", "300", account: @account, category_id: category("Shopping").id, date: Date.new(2026, 11, 20))
    assert_equal [["Fun", "0.00kr"], ["Shopping", "500.00kr"]], trends.less.map { |change| [change.category.name, change.money.to_s] }
  end

  test "it only looks at whole months that Tuppence knows about" do
    @account.update!(opened_on: Date.new(2026, 8, 10))
    (8..12).each { |month| spend 100, "Fun", month, day: 15 }
    assert_not trends.usual?
    assert_empty trends.changes
    assert_equal [Date.new(2026, 11), nil, Date.new(2026, 10)], [trends.month, trends.following, trends.previous]
    assert_equal Date.new(2026, 9), trends(month: Date.new(2020, 1)).month
    assert_nil trends(month: Date.new(2020, 1)).previous
    assert_equal Date.new(2026, 11), trends(month: Date.current).month
    assert_equal [8, 9, 10, 11, 12], trends.flows.map { |flow| flow.start.month }
    travel_to Time.zone.local(2027, 1, 2, 12)
    assert trends.usual?
  end

  test "money in and out has each month of a year, without transfers, and averages of whole ones" do
    savings = add_account("Savings", opened_on: Date.new(2025, 1, 1))
    owner.movements.new(kind: "transfer").record(description: "Transfer", date: Date.new(2026, 11, 5), from: @account, to: savings, amount: money(700))
    (1..12).each do |month|
      spend 100, "Fun", month
      add_movement("income", "300", account: @account, date: Date.new(2026, month, 2))
    end
    spend 50, "Fun", 12
    assert_equal [12, "300.00kr", "100.00kr"], [trends.flows.size, trends.flows[-2].in.to_s, trends.flows[-2].out.to_s]
    assert_equal ["300.00kr", "100.00kr", "200.00kr"], trends.average_flow.then { |flow| [flow.in, flow.out, flow.left].map(&:to_s) }
  end

  test "currencies are kept apart, with the busiest first" do
    pounds = add_account("Pounds", currency: "GBP", opened_on: Date.new(2025, 1, 1))
    2.times { spend 100, "Fun", 11 }
    add_movement("spending", "7", account: pounds, category_id: category("Fun").id, date: Date.new(2026, 11, 3))
    assert_equal %w[DKK GBP], Trends.currencies(owner)
    assert_equal ["200.00kr", "£7.00"], [trends, trends(currency: "GBP")].map { |some| some.histories.fetch(category("Fun")).most.money.to_s }
  end

  test "this month is beside what's usual by the same day" do
    (6..11).each do |month|
      spend 1000, "Home", month, day: 1
      spend 200, "Fun", month, day: 16
      spend 300, "Fun", month, day: Date.new(2026, month, -1).day
    end
    spend 1000, "Home", 12, day: 1
    spend 350, "Fun", 12, day: 10
    pace = SpendingPace.new(owner, currency: "DKK")
    assert pace.any?
    assert_equal ["1,350.00kr", "1,200.00kr"], [pace.now.spent, pace.now.usual].map(&:to_s)
    assert_equal ["1,000.00kr", "1,000.00kr"], [pace.days[8].spent, pace.days[8].usual].map(&:to_s)
    # Every payment on the last day of a shorter month is in by the end of this one.
    assert_equal [31, nil, "1,500.00kr"], [pace.days.size, pace.days.last.spent, pace.days.last.usual.to_s]
    assert_match(/\AM 0.0 /, pace.spent_line)
  end

  test "the last day of a short month is beside the last day of longer ones" do
    travel_to Time.zone.local(2027, 2, 28, 12)
    (8..12).each { |month| spend 1000, "Home", month, day: Date.new(2026, month, -1).day }
    spend 1000, "Home", 1, day: 31, year: 2027
    spend 1000, "Home", 2, day: 28, year: 2027
    pace = SpendingPace.new(owner, currency: "DKK")
    assert_equal ["0.00kr", "1,000.00kr"], pace.days.last(2).map { |day| day.usual.to_s }
    assert_equal pace.now.spent, pace.now.usual
  end

  test "there's no pace without enough whole months, or anything to compare with" do
    assert_not SpendingPace.new(owner, currency: "DKK").any?
    @account.update!(opened_on: Date.new(2026, 10, 1))
    spend 100, "Fun", 10
    assert_not SpendingPace.new(owner, currency: "DKK").any?
  end

  private

  def trends(currency: "DKK", month: nil) = Trends.new(owner, currency:, month:)

  def category(name) = owner.accounts.categories.find_by!(kind: "spending", name:)

  def money(amount) = Money.new(minor_units: amount * 100, currency: "DKK")

  def spend(amount, name, month, day: 3, year: 2026) = add_movement("spending", amount.to_s, account: @account, category_id: category(name).id, date: Date.new(year, month, day))
end
