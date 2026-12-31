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
    @presents = owner.accounts.categories.find_by!(name: "Presents")
    @bucket = owner.buckets.create!(name: "Presents", category: @presents)
  end

  test "it can have money in several accounts, with a total for each currency" do
    put "300"
    put "200", @saving
    put "50", @abroad
    assert_equal ["500.00kr", "£50.00"], money.totals(@bucket).map(&:to_s)
    assert_equal "9,700.00kr", money.free(@here).to_s
    assert_ledger_balances
  end

  test "payments in its category come out of it, and refunds go back in" do
    travel_to 2.days.from_now
    put "300"
    pay(@here, "120", "Example Toys", Date.current, category: "Presents")
    pay(@here, "80", "Example Café", Date.current, category: "Eating out")
    assert_equal 180_00, inside
    add_movement("income", "20", account: @here, category_id: @presents.id)
    assert_equal 200_00, inside
    # What was paid was in both the account and the bucket, so what's free is the same.
    assert_equal 9620_00, money.free(@here).minor_units
  end

  test "payments that were here first don't come out of it, but ones from later that day do" do
    other = owner.accounts.categories.find_by!(name: "Crafts")
    pay(@here, "100", "The Example Yarn Shop", [Date.yesterday, Date.current], category: "Crafts")
    travel 1.minute
    bucket = owner.buckets.create!(name: "Yarn", category: other)
    assert_equal 0, inside(bucket)
    travel 1.minute
    pay(@here, "30", "The Example Yarn Shop", Date.current, category: "Crafts")
    assert_equal(-30_00, inside(bucket))
  end

  test "an expected payment comes out before it arrives" do
    put "300"
    expected = owner.expected_payments.create!(name: "Example Toys", amount: "100", account: @here, category: @presents, paid_on: Date.current)
    assert_equal 200_00, inside
    travel 1.minute
    pay(@here, "100", "Example Toys", Date.current, category: "Presents")
    expected.tick_off(owner.movements.newest_first.first)
    assert_equal 200_00, inside
  end

  test "what was spent stays spent when it gets another category, or that's removed" do
    put "300"
    travel 1.minute
    pay(@here, "100", "Example Toys", Date.current, category: "Presents")
    travel 1.minute
    assert @bucket.change(category_id: owner.accounts.categories.find_by!(name: "Crafts").id)
    assert_equal 200_00, inside
    travel 1.minute
    pay(@here, "50", "The Example Yarn Shop", Date.current, category: "Crafts")
    assert_equal 150_00, inside
    travel 1.minute
    owner.accounts.categories.find_by!(name: "Crafts").remove_category
    assert_nil @bucket.reload.category_id
    assert_equal 150_00, inside
  end

  test "paying from another account than the money is in can be evened out" do
    put "300", @saving
    travel 1.minute
    pay(@here, "100", "Example Toys", Date.current, category: "Presents")
    assert_equal ["200.00kr"], money.totals(@bucket).map(&:to_s)
    # It keeps nothing back where it has less than nothing.
    assert_equal 9900_00, money.free(@here).minor_units

    assert_equal 100_00, BucketMove.even_out(@bucket, @here.id).money.minor_units
    assert_equal [0, 200_00], [inside, inside(@bucket, @saving)]
    assert_nil BucketMove.even_out(@bucket, @here.id)
  end

  test "money that isn't there can't go in, or come out" do
    assert_not move(way: "in", amount: "10000.01").save
    assert move(way: "in", amount: "10000").save
    another = owner.buckets.create!(name: "Tattoos")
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

  test "a category only has one bucket, and only what's spent can have one" do
    assert_not owner.buckets.new(name: "More", category: @presents).valid?
    assert_not owner.buckets.new(name: "More", category: owner.accounts.categories.find_by!(name: "Salary")).valid?
    assert_not owner.buckets.new(name: "More", category: @here).valid?
    assert_not owner.buckets.new(name: "presents").valid?
  end

  # In plans.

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

  test "what a bucket pays for never comes off the plan" do
    monthly "400"
    plan = start
    plan.lines.find_by!(kind: "unexpected").update!(amount: "1000")
    left = plan.reload.left(@here)
    travel_to 5.days.from_now
    owner.expected_payments.create!(name: "Example Toys", amount: "50", account: @here, category: @presents, paid_on: Date.current)
    assert_equal left, Plan.find(plan.id).left(@here)
    pay(@here, "250", "Example Toys", Date.current, category: "Presents")
    assert_equal left, Plan.find(plan.id).left(@here)
    assert_equal 100_00, inside

    # What the bucket didn't have comes off what's spare.
    pay(@here, "175", "Example Toys", Date.current, category: "Presents")
    assert_equal left.minor_units - 75_00, Plan.find(plan.id).left(@here).minor_units
    safe = SafeToSpend.new(owner).lines.find { |some| some.account == @here }
    assert_equal Plan.find(plan.id).left(@here), safe.once_arrived
  end

  test "a line first makes up for what the bucket was short of" do
    travel 1.minute
    pay(@here, "300", "Example Toys", Date.current, category: "Presents")
    monthly "400"
    plan = start
    assert_equal 100_00, inside
    assert_equal 9600_00, plan.left(@here).minor_units
  end

  test "a new plan leaves out what a bucket pays for" do
    pay(@here, "200", "Example Toys", days { |date| date.day == 10 }, category: "Presents")
    pay(@here, "300", "Example Café", days { |date| [3, 17].include?(date.day) }, category: "Eating out")
    names = start.lines.map(&:name)
    assert_not_includes names, "Example Toys"
    assert_not_includes names, "Presents"
    @bucket.destroy!
    assert_includes start.lines.map(&:name), "Example Toys"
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
