require "test_helper"

class TrendHighlightTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers

  setup do
    travel_to PAYDAY.noon
    add_example_accounts
  end

  test "there isn't one when nothing's different, or nothing's known" do
    assert_nil find
    pay(@here, "100", "Example Shop", days { |date| date.day == 3 })
    assert_nil find
  end

  test "a new price comes first, but only while it's news" do
    pay(@here, "149", "Example Phones", fifths { |date| date < Date.new(2026, 11, 1) })
    pay(@here, "169", "Example Phones", fifths { |date| date > Date.new(2026, 11, 1) })
    pay(@here, "900", "Example Café", Date.new(2026, 12, 4), category: "Eating out")
    assert_equal :pace, find.kind

    # It had been paid twice by 5 December.
    travel_to Date.new(2026, 12, 18).noon
    assert_equal [:price, "169.00kr"], [find.kind, find.about.now.to_s]
    travel_to Date.new(2026, 12, 19).noon
    assert_equal :pace, find.kind
  end

  test "the bill that changed most is the one, whether it went up or down" do
    {"Example Phones" => %w[149 169], "Example Power" => %w[400 300]}.each do |name, (before, now)|
      pay(@here, before, name, fifths { |date| date < Date.new(2026, 11, 1) })
      pay(@here, now, name, fifths { |date| date > Date.new(2026, 11, 1) })
    end
    travel_to Date.new(2026, 12, 10).noon
    assert_equal "Example Power", find.about.name
  end

  test "a new price in another currency comes before what's different in the busiest one" do
    pay(@here, "100", "Example Shop", days { |date| date.day.in?([3, 13]) })
    pay(@here, "900", "Example Café", Date.new(2026, 12, 4), category: "Eating out")
    pay(@abroad, "7", "Example Storage", fifths { |date| date < Date.new(2026, 11, 1) })
    pay(@abroad, "9", "Example Storage", fifths { |date| date > Date.new(2026, 11, 1) })
    travel_to Date.new(2026, 12, 10).noon
    assert_equal [:price, "GBP"], [find.kind, find.currency]
  end

  test "this month so far has to be far enough along, so it's last month until then" do
    pay(@here, "100", "Example Café", days { |date| date.day == 3 }, category: "Eating out")
    pay(@here, "250", "Example Café", Date.new(2026, 11, 20), category: "Eating out")
    pay(@here, "400", "Example Café", Date.new(2026, 12, 4), category: "Eating out")
    travel_to Date.new(2026, 12, 9).noon
    assert_equal [:change, "Eating out", "250.00kr", Date.new(2026, 11, 1)], [find.kind, find.about.category.name, find.about.difference.to_s, find.month]
    travel_to Date.new(2026, 12, 10).noon
    assert_equal :pace, find.kind
  end

  test "a month that's about the same as usual isn't worth saying" do
    pay(@here, "100", "Example Shop", days { |date| date.day == 3 })
    pay(@here, "9", "Example Café", Date.new(2026, 12, 4), category: "Eating out")
    assert_nil find
    pay(@here, "1", "Example Café", Date.new(2026, 12, 4), category: "Eating out")
    assert_equal :pace, find.kind
  end

  test "it never says that what isn't sorted yet has changed" do
    pay(@here, "100", "Example Shop", days { |date| date.day == 3 })
    pay(@here, "900", "Something", Date.new(2026, 11, 20), category: nil)
    assert_nil find
    pay(@here, "50", "Example Café", Date.new(2026, 11, 20), category: "Eating out")
    assert_equal "Eating out", find.about.category.name
  end

  private

  def find = TrendHighlight.find(owner)

  def fifths(&) = days { |date| date.day == 5 }.select(&)
end
