require "test_helper"

class CategoryHistoryTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers

  setup do
    travel_to Time.zone.local(2026, 12, 30, 12)
    @groceries = owner.accounts.categories.find_by!(name: "Groceries")
  end

  test "it has each month of the last year, with refunds taken off and currencies apart" do
    here, abroad = add_account, add_account("Pounds", currency: "GBP")
    spend("100", here, Date.new(2026, 1, 31))
    spend("40", here, Date.new(2026, 3, 1))
    spend("999", here, Date.new(2025, 12, 31))
    spend("7", abroad, Date.new(2026, 12, 1))
    add_movement("income", "60", account: here, category_id: @groceries.id, date: Date.new(2026, 3, 2))

    kroner, pounds = CategoryHistory.all(@groceries)
    assert_equal %w[DKK GBP], [kroner.currency, pounds.currency]
    assert_equal [Date.new(2026, 1), Date.new(2026, 12), 12], [kroner.months.first.start, kroner.months.last.start, kroner.months.size]
    assert_equal ["100.00kr", "0.00kr", "-20.00kr", "0.00kr"], kroner.months.first(4).map { |month| month.money.to_s }
    assert_equal Date.new(2026, 1), kroner.most.start
    assert_equal "£7.00", pounds.months.last.money.to_s
  end

  test "it starts when the accounts do, and the average only has whole months" do
    account = add_account(opened_on: Date.new(2026, 9, 15))
    spend("500", account, Date.new(2026, 9, 20))
    spend("100", account, Date.new(2026, 10, 1))
    spend("50.01", account, Date.new(2026, 11, 30))
    spend("900", account, Date.current)

    history = CategoryHistory.all(@groceries).sole
    assert_equal [9, 10, 11, 12], history.months.map { |month| month.start.month }
    assert_equal [10, 11], history.whole_months.map { |month| month.start.month }
    assert_equal 75_01, history.average.minor_units
  end

  test "a new account doesn't have an average, or anything to compare" do
    spend("5", add_account(opened_on: Date.new(2026, 12, 1)), Date.current)
    history = CategoryHistory.all(@groceries).sole
    assert_not history.any?
    assert_nil history.average
  end

  test "looking further back moves the year, and income counts up" do
    salary = owner.accounts.categories.find_by!(name: "Salary")
    add_movement("income", "80", account: add_account(opened_on: Date.new(2024, 1, 1)), category_id: salary.id, date: Date.new(2025, 6, 1))
    assert_empty CategoryHistory.all(salary)
    months = CategoryHistory.all(salary, showing: Date.new(2025, 6, 1)).sole.months
    assert_equal [Date.new(2025, 6), Date.new(2026, 5), "80.00kr"], [months.first.start, months.last.start, months.first.money.to_s]
  end

  private

  def spend(amount, account, date) = add_movement("spending", amount, account:, date:, category_id: @groceries.id)
end
