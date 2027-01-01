require "test_helper"

class MainCurrencyTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers

  setup do
    @krone = add_account("Everyday", currency: "DKK", starting_balance: "100")
    @euro = add_account("Abroad", currency: "EUR", starting_balance: "100")
    @pound = add_account("Pounds", currency: "GBP", starting_balance: "100")
  end

  test "the others are in alphabetical order" do
    assert_equal %w[DKK EUR GBP], owner.currencies
    prefer "GBP"
    assert_equal %w[GBP DKK EUR], owner.currencies
    assert_equal %w[GBP DKK EUR], owner.balances.map(&:currency)
  end

  test "trends start with it, and then the busiest" do
    2.times { add_movement("spending", "1", account: @euro) }
    add_movement("spending", "1", account: @krone)
    add_movement("spending", "1", account: @pound)
    assert_equal %w[EUR DKK GBP], Trends.currencies(owner)
    prefer "GBP"
    assert_equal %w[GBP EUR DKK], Trends.currencies(owner)
  end

  test "plans, buckets and what's safe to spend start with it" do
    prefer "GBP"
    accounts = [@krone, @euro, @pound]
    plan = Plan.start(owner, account_ids: accounts.map(&:id), ends_on: 2.weeks.from_now.to_date)
    assert_equal [@pound, @krone, @euro], plan.ordered_accounts
    assert_equal %w[GBP DKK EUR], SafeToSpend.new(owner).totals.map { |total| total.amount.currency }

    bucket = owner.buckets.create!(name: "Holiday")
    accounts.each { |account| bucket.entries.create!(account:, minor_units: 10_00, name: "Put in", made_on: Date.current) }
    assert_equal %w[GBP DKK EUR], BucketMoney.new(owner).totals(bucket).map(&:currency)
  end

  test "it has to be one that Tuppence knows" do
    assert_not owner.update(main_currency: "XXX")
    assert owner.update(main_currency: nil)
  end

  private

  def prefer(currency) = owner.update!(main_currency: currency)
end
