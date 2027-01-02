require "test_helper"

class MissedBillTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers

  setup do
    travel_to PAYDAY.noon
    add_example_accounts
    checked @here
  end

  test "a monthly bill is missed once it's clearly late, for about two weeks" do
    monthly "Example Phones", "149", until_day: december(5)
    {january(12) => false, january(13) => true, january(26) => true, january(27) => false}.each do |day, missed|
      at day
      assert_equal missed, all.any?, day.to_s
    end
    at january(13)
    missed = all.sole
    assert_equal ["Example Phones", january(5), december(5), "149.00kr"], [missed.name, missed.due_on, missed.last_on, missed.money.to_s]
    assert_includes owner.movements.pluck(:id), missed.movement_id
    pay @here, "149", "Example Phones", january(13)
    assert_empty all
  end

  test "it isn't missed until the account has been checked since" do
    monthly "Example Phones", "149", until_day: december(5)
    travel_to january(15).noon
    assert_empty all
    checked @here
    assert all.one?
  end

  test "an account with payments added by hand is known up to the latest one" do
    monthly "Example Storage", "9", until_day: december(5), account: @abroad
    travel_to january(15).noon
    assert_empty all
    pay @abroad, "3", "Example Café", january(14)
    assert_equal ["Example Storage"], all.map(&:name)
  end

  test "something weekly is missed if it always costs the same, and otherwise it's a habit" do
    fridays = days { |date| date.friday? && date > PAYDAY - 90 }
    pay @here, "300", "Pocket money", fridays
    fridays.each.with_index { |date, index| pay @here, (100 + index).to_s, "Example Supermarket", date }
    at january(5)
    assert_equal ["Pocket money"], all.map(&:name)
  end

  test "something that comes and goes isn't missed" do
    pay @here, "149", "Example Haircuts", [0, 1, 2, 4, 5].map { |back| december(5) << back }
    at january(15)
    assert_empty all
  end

  test "a bill paid from another account, or at another price, has come" do
    monthly "Example Phones", "149", until_day: december(5)
    monthly "Example Power", "400", until_day: december(5)
    at january(15)
    assert_equal ["Example Phones", "Example Power"], all.map(&:name)
    pay @pocket, "149", "Example Phones", january(5)
    pay @pocket, "30", "Example Power", january(5)
    assert_equal ["Example Power"], all.map(&:name)
  end

  test "money moved between the owner's own accounts is up to them" do
    move @here, @pocket, "500", days { |date| date.day == 5 }
    at january(15)
    assert_empty all
  end

  test "the plan keeps track of what it has once, and knows what the owner has ticked off" do
    monthly "Example Phones", "149", until_day: december(5)
    plan = Plan.start(owner, account_ids: [@here.id], ends_on: january(29))
    line = plan.lines.find_by!(name: "Example Phones")
    at january(15)
    assert_empty all(plan)
    assert_equal ["Example Phones"], Overview.new(owner).late.map(&:name)
    assert_empty Overview.new(owner).missed_bills
    line.update!(times: 2)
    assert all(plan).one?
    line.update!(paid: true)
    assert_empty all(plan)
  end

  private

  def december(day) = Date.new(2026, 12, day)

  def january(day) = Date.new(2027, 1, day)

  def monthly(name, amount, until_day:, account: @here) = pay(account, amount, name, (0..6).map { |back| until_day << back })

  def at(day)
    travel_to day.noon
    checked @here
  end

  def checked(account)
    owner.file_imports.create!(account:, fingerprint: "example", payments: [], first_on: Date.current - 7, last_on: Date.current,
      opening_minor_units: 0, closing_minor_units: 0, gaps: [], imported_at: Time.current)
  end

  def all(plan = nil) = MissedBill.all(User.find(owner.id), plan: plan && Plan.find(plan.id))
end
