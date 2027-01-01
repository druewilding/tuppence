require "test_helper"

class BucketTest < ActiveSupport::TestCase
  include SignInHelpers
  include LedgerHelpers
  include PlanHelpers
  include ConnectedAppHelpers

  setup do
    travel_to PAYDAY.noon
    @here = add_account("Here", opened_on: Date.new(2024, 12, 1), starting_balance: "10000")
    @saving = add_account("Rainy day", kind: "savings", opened_on: Date.new(2024, 12, 1), starting_balance: "5000")
    @abroad = add_account("Abroad", currency: "GBP", opened_on: Date.new(2024, 12, 1), starting_balance: "500")
    @bucket = owner.buckets.create!(name: "Presents")
  end

  test "it can have money in several accounts, with a total for each currency" do
    put "300"
    put "200", @saving
    put "50", @abroad
    assert_equal ["500.00kr", "£50.00"], money.totals(@bucket).map(&:to_s)
    assert_equal "9,700.00kr", money.free(@here).to_s
    assert_ledger_balances
  end

  test "money that isn't there can't go in, or come out" do
    assert_not move(way: "in", amount: "10000.01").save
    assert move(way: "in", amount: "10000").save
    another = owner.buckets.create!(name: "Holiday")
    assert_not move(bucket: another, way: "in", amount: "1").save
    assert_not move(way: "out", amount: "10000.01").save
    assert_not move(bucket: another, way: "in", amount: "1", other_id: 0).save

    # From one bucket to another.
    assert move(bucket: another, way: "in", amount: "4000", other_id: @bucket.id).save
    assert_equal [6000_00, 4000_00], [inside, inside(another)]
    assert move(way: "out", amount: "6000").save
    assert_equal 0, inside
    ["", "lots", "0", "-5"].each { |amount| assert_not move(way: "in", amount:).save, amount }
  end

  test "an account with less than its buckets say is short" do
    put "9000"
    assert_empty money.short
    pay(@here, "1500", "Example Café", Date.current, category: "Eating out")
    assert_equal [[@here, 500_00]], money.short.map { |account, missing| [account, missing.minor_units] }
  end

  test "spending leaves it alone until the owner takes the money out" do
    put "3000"
    plan = start
    left = plan.left(@here)
    assert_equal 7000_00, left.minor_units
    travel_to 5.days.from_now
    pay(@here, "2500", "Example Travel", Date.current, category: "Fun")
    assert_equal 3000_00, inside
    assert_equal 4500_00, Plan.find(plan.id).left(@here).minor_units
    assert move(way: "out", amount: "2500").save
    assert_equal left, Plan.find(plan.id).left(@here)
    assert_equal left, SafeToSpend.new(owner).lines.find { |some| some.account == @here }.once_arrived
  end

  test "two can't have the same name" do
    assert_not owner.buckets.new(name: "presents").valid?
  end

  # In plans.

  test "taking out what a plan put in, and then lowering that, keeps nothing back" do
    monthly "400"
    plan = start
    assert move(way: "out", amount: "400").save
    plan = Plan.find(plan.id)
    assert_equal 10000_00, plan.left(@here).minor_units
    plan.lines.find_by!(kind: "bucket").update!(amount: "100")
    assert_equal(-300_00, inside)
    assert_equal 10000_00, Plan.find(plan.id).left(@here).minor_units
  end

  test "a new plan puts in the monthly amount, which is still there after payday" do
    monthly "400"
    plan = start
    assert_equal ["Presents", 400_00], plan.lines.where(kind: "bucket").sole.then { |line| [line.name, line.minor_units] }
    assert_equal 400_00, inside
    assert_equal 9600_00, plan.left(@here).minor_units

    travel_to plan.ends_on.noon
    second = start(ends_on: Date.new(2027, 2, 26))
    assert_equal 800_00, inside
    assert_equal 9200_00, second.left(@here).minor_units
    # Once it's over, deleting it changes nothing.
    travel 1.day
    plan.reload.destroy!
    assert_equal 800_00, inside
    second.reload.destroy!
    assert_equal 400_00, inside
  end

  test "a second plan for the same days doesn't put it in twice" do
    monthly "400"
    start
    assert_equal 0, start.lines.where(kind: "bucket").sole.minor_units
    assert_equal 400_00, inside
  end

  test "a plan made just before payday puts in what's for the next month" do
    monthly "400"
    plan = start
    travel_to (plan.ends_on - 1).noon
    second = start(ends_on: Date.new(2027, 2, 26))
    assert_equal 400_00, second.lines.where(kind: "bucket").sole.minor_units
    assert_equal 800_00, inside
    # One that only moves payday by a few days isn't for another month.
    assert_equal 0, start(ends_on: Date.new(2027, 3, 1)).lines.where(kind: "bucket").sole.minor_units
    assert_equal 800_00, inside
  end

  test "what a plan that's over put in stays there, whatever happens to its line" do
    monthly "400"
    plan = start
    travel_to (plan.ends_on + 1).noon
    line = PlanLine.find_by!(plan:, kind: "bucket")
    line.update!(amount: "100")
    assert_equal 400_00, inside
    line.destroy!
    assert_equal 400_00, inside
    Plan.find(plan.id).destroy!
    assert_equal 400_00, inside
  end

  test "deleting a plan's only account leaves what's in buckets in other accounts" do
    monthly "400"
    monthly "300", @saving
    start
    Account.find(@here.id).remove(even_if_used: true)
    assert_empty owner.plans.reload
    assert_equal 300_00, inside(@bucket, @saving)
  end

  test "changing the line changes the bucket, and so does taking it out" do
    monthly "400"
    plan = start
    line = plan.lines.where(kind: "bucket").sole
    assert plan.revise(ends_on: plan.ends_on, lines: {line.id.to_s => {"amount" => "150", "paid" => "1"}})
    assert_equal [150_00, false], [inside, line.reload.paid]
    assert_equal 9850_00, plan.reload.left(@here).minor_units
    assert_not plan.revise(ends_on: plan.ends_on, lines: {line.id.to_s => {"amount" => "-1"}})
    line.reload.destroy!
    assert_equal 0, inside
  end

  test "it gets money from an account that isn't in the plan, which can join it" do
    monthly "400", @saving
    plan = start
    assert_equal 400_00, inside(@bucket, @saving)
    plan.add_account(@saving.id)
    assert_equal 400_00, plan.lines.where(kind: "bucket").sole.minor_units
    assert_equal 400_00, inside(@bucket, @saving)
    plan.remove_account(@saving.id)
    assert_equal 400_00, inside(@bucket, @saving)
    plan.destroy!
    assert_equal 0, inside(@bucket, @saving)
  end

  test "removing a bucket takes it out of the plan that's going, and frees its money" do
    monthly "400"
    plan = start
    @bucket.destroy!
    assert_empty plan.reload.lines.where(kind: "bucket")
    assert_equal 10000_00, plan.left(@here).minor_units
    assert_empty BucketEntry.all
  end

  test "undoing what an app did to a line puts the bucket back too" do
    monthly "400"
    plan = start
    line = plan.lines.where(kind: "bucket").sole
    line.minor_units = 100_00
    change = PlanChange.make(plan, app: make_token.connected_app, changed: [line])
    assert_equal 100_00, inside
    assert_equal 1, change.undo
    assert_equal 400_00, inside

    removal = PlanChange.make(plan.reload, app: make_token.connected_app, removed: [plan.lines.where(kind: "bucket").sole])
    assert_equal 0, inside
    # As it was kept before there were buckets.
    other = plan.lines.create!(kind: "other", name: "Dentist", account: @here, amount: "300")
    old = PlanChange.make(plan.reload, app: make_token.connected_app, removed: [other])
    old.update!(items: old.items.map { |item| item.merge("before" => item["before"].except("bucket_id")) })
    assert_equal [1, 1], [removal.undo, old.undo]
    assert_equal 400_00, inside
  end

  private

  def money = BucketMoney.new(User.find(owner.id))

  def inside(bucket = @bucket, account = @here) = money.then { |some| some.in_account(some.buckets.find { |one| one.id == bucket.id }, account).minor_units }

  def put(amount, account = @here) = assert(move(way: "in", amount:, account_id: account.id).save)

  def move(bucket: @bucket, account_id: @here.id, **) = BucketMove.new(bucket:, account_id:, **)

  def monthly(amount, account = @here) = @bucket.amounts.create!(account:, minor_units: Money.parse(amount, account.currency).minor_units)

  def start(ends_on: Date.new(2027, 1, 29)) = Plan.start(User.find(owner.id), account_ids: [@here.id], ends_on:)
end
