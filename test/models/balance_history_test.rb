require "test_helper"

class BalanceHistoryTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers

  setup { travel_to Time.zone.local(2026, 12, 30, 12) }

  test "it has every day of the last three months, and ends with the balance" do
    account = add_account(starting_balance: "100")
    add_movement("spending", "30", account:, date: Date.new(2026, 6, 1))
    add_movement("income", "50", account:, date: Date.new(2026, 12, 1))
    add_movement("spending", "5", account:, date: Date.new(2026, 12, 1))
    add_movement("spending", "15", account:)

    history = history_of(account)
    assert_equal [Date.new(2026, 9, 30), Date.new(2026, 12, 30)], [history.days.first.date, history.days.last.date]
    assert_equal ["70.00kr", "70.00kr", "115.00kr", "115.00kr", "100.00kr"],
      [history.days.first, on(history, 11, 30), on(history, 12, 1), on(history, 12, 29), history.days.last].map { |day| day.money.to_s }
    assert_equal account.balance, history.days.last.money
    assert_equal Date.new(2026, 12, 29), history.highest.date
    assert_equal Date.new(2026, 11, 30), history.lowest.date
    history.days.each { |day| assert_equal account.balance_on(day.date), day.money }
  end

  test "a newer account starts on the day it was opened, and needs two days for a line" do
    history = history_of(add_account(opened_on: Date.new(2026, 12, 28), starting_balance: "100"))
    assert_equal 3, history.days.size
    assert_not history.changed?
    assert_not history_of(add_account("New", opened_on: Date.current)).any?
  end

  test "a transfer counts from the day it arrived" do
    from, to = add_account("From"), add_account("To")
    transfer = add_movement("transfer", "40", account: from, to_account_id: to.id, date: Date.new(2026, 12, 4))
    to.bank_transactions.create!(movement: transfer, date: Date.new(2026, 12, 7), minor_units: 40_00, details: {})

    histories = BalanceHistory.all([from, to])
    assert_equal "-40.00kr", on(histories[from.id], 12, 4).money.to_s
    assert_equal ["0.00kr", "40.00kr"], [on(histories[to.id], 12, 6), on(histories[to.id], 12, 7)].map { |day| day.money.to_s }
  end

  # Otherwise it reads everything in the account again for each transfer, which takes seconds once there are thousands.
  test "the day a transfer arrived is looked up by its movement" do
    query = Entry.joins(:movement).group(:account_id, Entry::COUNTS_FROM).select("SUM(minor_units)")
    plan = Entry.connection.select_all("EXPLAIN QUERY PLAN #{query.to_sql}").rows.map(&:last)
    assert plan.any? { |step| step.match?(/bank_transactions USING .*movement_id=\?/) }, plan.join("\n")
  end

  private

  def history_of(account) = BalanceHistory.all([account]).fetch(account.id)

  def on(history, month, day) = history.days.find { |one| one.date == Date.new(2026, month, day) }
end
