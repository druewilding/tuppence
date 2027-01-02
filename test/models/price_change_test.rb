require "test_helper"

class PriceChangeTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers

  setup do
    travel_to PAYDAY.noon
    add_example_accounts
  end

  test "a bill that went up says from when, and what it comes to in a year" do
    monthly "149", *["149"] * 5, "169", "169"
    change = changes.sole
    assert_equal ["149.00kr", "169.00kr", "240.00kr", Date.new(2026, 11, 5)], [change.before.to_s, change.now.to_s, change.extra_per_year.to_s, change.since]
    assert change.more?
    assert_includes owner.movements.pluck(:id), change.movement_id
  end

  test "one that went down costs less a year" do
    monthly "169", "169", "169", "149", "149"
    assert_equal ["-240.00kr", false], changes.sole.then { |change| [change.extra_per_year.to_s, change.more?] }
  end

  test "something extra once isn't a new price once it's back to normal" do
    monthly "149", "149", "149", "180", "149"
    assert_empty changes
  end

  test "something that was always the same may have a new price the first time it's different" do
    monthly "149", "149", "149", "169"
    change = changes.sole
    assert_equal ["149.00kr", "169.00kr", "240.00kr", Date.new(2026, 12, 5)], [change.before.to_s, change.now.to_s, change.extra_per_year.to_s, change.since]
    assert_not change.sure?
  end

  test "it's only sure once it's been paid twice" do
    monthly "149", "149", "149", "169", "169"
    assert changes.sole.sure?
  end

  test "something that wasn't the same often enough right before has to be paid twice" do
    monthly "149", "149", "169"
    assert_empty changes
  end

  test "another amount right after something extra isn't a new price yet" do
    monthly "149", "149", "149", "180", "169"
    assert_empty changes
  end

  test "something else from the same shop between two bills isn't a new price" do
    monthly(*["149"] * 6)
    pay(@here, "49", "Example Phones", Date.new(2026, 12, 20))
    assert_empty changes
  end

  test "something else from the same shop on the day of the bill isn't a new price" do
    monthly(*["149"] * 6)
    pay(@here, "49", "Example Phones", Date.new(2026, 12, 5))
    assert_empty changes
  end

  test "two bills that are always paid on the same day may have a new price" do
    monthly(*["149"] * 5, "169")
    monthly(*["99"] * 6)
    assert_equal ["248.00kr", "268.00kr", false], changes.sole.then { |change| [change.before.to_s, change.now.to_s, change.sure?] }
  end

  test "a bill that skipped a month may have a new price" do
    (2..6).each { |back| pay(@here, "149", "Example Phones", Date.new(2026, 12, 5) << back) }
    pay(@here, "169", "Example Phones", Date.new(2026, 12, 5))
    assert_equal ["169.00kr", false], changes.sole.then { |change| [change.now.to_s, change.sure?] }
  end

  test "something weekly has to be paid twice" do
    (0..8).each { |back| pay(@here, back.zero? ? "60" : "50", "Example Yoga", Date.new(2026, 12, 15) - back * 7) }
    assert_empty changes
  end

  test "it's news the first time, and again once it's sure" do
    monthly "149", "149", "149", "169"
    assert changes.sole.news?(Date.new(2026, 12, 18))
    assert_not changes.sole.news?(Date.new(2026, 12, 19))
    travel_to Date.new(2027, 1, 6).noon
    pay(@here, "169", "Example Phones", Date.new(2027, 1, 5))
    assert changes.sole.then { |change| change.sure? && change.news? }
  end

  test "the ones it isn't sure of come last" do
    monthly "149", "149", "149", "169", "169"
    [300, 100, 100, 100].each_with_index { |amount, back| pay(@here, amount.to_s, "Example Power", Date.new(2026, 12, 5) << back) }
    assert_equal ["Example Phones", "Example Power"], changes.map(&:name)
  end

  test "something extra in between doesn't hide a new price" do
    monthly "149", "149", "149", "169", "180", "169"
    assert_equal ["149.00kr", Date.new(2026, 10, 5)], changes.sole.then { |change| [change.before.to_s, change.since] }
  end

  test "a bill that's different every time doesn't have a price" do
    monthly "900", "940", "890", "910", "930", "920", "905"
    assert_empty changes
  end

  test "a bill that varies doesn't have a price because it was the same twice" do
    monthly "500", "500", "620", "480", "550", "610"
    assert_empty changes
  end

  test "a change that's only the exchange rate isn't a new price" do
    monthly "170.20", "170.20", "170.20", "170.21"
    assert_empty changes
  end

  test "a change that's only the exchange rate doesn't hide a new price from before it" do
    monthly "149", "149", "149", "170.20", "170.20", "170.21"
    assert_equal ["149.00kr", Date.new(2026, 10, 5)], changes.sole.then { |change| [change.before.to_s, change.since] }
  end

  test "something yearly only has to be paid once at each price" do
    pay(@abroad, "240", "Example Car Tax", Date.new(2025, 2, 9))
    pay(@abroad, "250", "Example Car Tax", Date.new(2026, 2, 9))
    assert_empty changes
    assert_equal "£10.00", changes("GBP").sole.extra_per_year.to_s
  end

  test "transfers aren't bills" do
    move(@here, @pocket, "100", months_back(6..9))
    move(@here, @pocket, "120", months_back(0..5))
    assert_empty changes
  end

  private

  def changes(currency = "DKK") = PriceChange.all(owner, currency:)

  # Paid on the 5th of each month, with the latest last.
  def monthly(*amounts) = amounts.reverse.each_with_index { |amount, back| pay(@here, amount, "Example Phones", Date.new(2026, 12, 5) << back) }

  def months_back(range) = range.map { |back| Date.new(2026, 12, 5) << back }
end
