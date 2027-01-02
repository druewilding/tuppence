require "test_helper"

class OverviewTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers

  test "starred accounts are the ones shown, or the first few until there are any" do
    accounts = ("A".."G").map { |name| add_account(name) }
    assert_equal %w[A B C D E], names
    accounts.values_at(5, 2).each { |account| account.update!(starred: true) }
    assert_equal %w[C F], names
    accounts[5].close
    assert_equal %w[C], names
  end

  test "it adds up every account in each currency, if there's more than one" do
    add_account("Here", starting_balance: "100", starred: true)
    assert_empty Overview.new(owner).totals
    add_account("There", starting_balance: "20")
    add_account("Pounds", currency: "GBP", starting_balance: "5")
    assert_equal [["DKK", 120_00], ["GBP", 5_00]], Overview.new(owner).totals.map { |money| [money.currency.to_s, money.minor_units] }.sort
  end

  test "it says what's left in the plan, what's short, and what's late" do
    travel_to PAYDAY.noon
    here = add_account("Here", starting_balance: "1000")
    add_account("Other")
    assert_nil Overview.new(owner).lines.first.left

    plan = Plan.start(owner, account_ids: [here.id], ends_on: Date.new(2027, 1, 29))
    plan.lines.destroy_all
    line = ->(name, amount, **details) { plan.lines.create!(kind: "bill", account: here, name:, amount:, **details) }
    line.call("Example Union", "300", due_on: Date.new(2027, 1, 5))
    line.call("Every week", "10", due_on: Date.new(2027, 1, 1), times: 4)
    line.call("Whenever", "10")

    assert_equal [650_00, nil], Overview.new(owner).lines.map { |one| one.left&.minor_units }
    assert_empty Overview.new(owner).short
    travel_to Date.new(2027, 1, 8).noon
    assert_empty Overview.new(owner).late
    travel_to Date.new(2027, 1, 9).noon
    assert_equal ["Example Union"], Overview.new(owner).late.map(&:name)

    pay(here, "800", "Big surprise", Date.current)
    assert_equal [[here, 150_00]], Overview.new(owner).short.map { |account, money| [account, money.minor_units] }
    travel_to Date.new(2027, 1, 30).noon
    assert_nil Overview.new(owner).plan
    assert_empty Overview.new(owner).late
  end

  test "it says which accounts run out before payday, though the plan fits" do
    travel_to PAYDAY.noon
    here = add_account("Here", starting_balance: "100")
    assert_empty Overview.new(owner).short_on_the_way
    plan = Plan.start(owner, account_ids: [here.id], ends_on: Date.new(2027, 1, 29))
    plan.lines.destroy_all
    plan.lines.create!(kind: "bill", account: here, name: "Example Union", amount: "300", due_on: Date.new(2027, 1, 5))
    plan.lines.create!(kind: "other", account: here, name: "From savings", amount: "-300")
    assert_empty Overview.new(owner).short
    assert_equal [here], Overview.new(owner).short_on_the_way.map(&:account)
  end

  test "the latest payments are there however old they are" do
    account = add_account(starting_balance: "50")
    7.times { |days| add_movement("spending", "5", account:, description: "Tea #{days}", date: (20 + days).days.ago.to_date) }
    assert_equal ["Tea 0", "Tea 1", "Tea 2", "Tea 3", "Tea 4"], Overview.new(owner).latest.map(&:description)
  end

  test "this month so far is in the busiest currency that has enough to compare it with" do
    travel_to PAYDAY.noon
    assert_nil Overview.new(owner).pace
    new = add_account("New", opened_on: Date.new(2026, 12, 1))
    pay(new, "10", "Example Shop", days { |date| date > Date.new(2026, 12, 5) })
    assert_nil Overview.new(owner).pace
    pay(add_account("Abroad", currency: "GBP", opened_on: Date.new(2026, 1, 1)), "7", "Example Pub", days { |date| date.day == 3 && date > Date.new(2026, 1, 1) })
    assert_equal "GBP", Overview.new(owner).pace.currency
  end

  test "the new price that makes the most difference is the one, whether it went up or down" do
    travel_to Date.new(2026, 12, 10).noon
    add_example_accounts
    assert_nil Overview.new(owner).price_change
    new_price(@abroad, "Example Storage", "7", "9")
    assert_equal "Example Storage", Overview.new(owner).price_change.name
    new_price(@here, "Example Phones", "149", "169")
    new_price(@here, "Example Power", "400", "300")
    assert_equal "Example Power", Overview.new(owner).price_change.name
  end

  test "a new price that's sure comes before one that may only be something extra" do
    travel_to Date.new(2026, 12, 10).noon
    add_example_accounts
    pay(@here, "100", "Example Water", days { |date| date.day == 5 && date < Date.new(2026, 12, 1) })
    pay(@here, "900", "Example Water", Date.new(2026, 12, 5))
    assert_equal "Example Water", Overview.new(owner).price_change.name
    new_price(@here, "Example Phones", "149", "169")
    assert_equal "Example Phones", Overview.new(owner).price_change.name
  end

  private

  def new_price(account, name, before, now)
    pay(account, before, name, days { |date| date.day == 5 && date < Date.new(2026, 11, 1) })
    pay(account, now, name, days { |date| date.day == 5 && date > Date.new(2026, 11, 1) })
  end

  def names = Overview.new(owner).lines.map { |line| line.account.name }
end
