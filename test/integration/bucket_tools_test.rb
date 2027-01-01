require "test_helper"

# The tools that let AI apps look after the owner's buckets.
class BucketToolsTest < ActionDispatch::IntegrationTest
  include LedgerHelpers

  setup do
    # A plan that started at the end of December, with someone who's paid on the last working day of each month.
    travel_to Time.zone.local(2027, 1, 1, 12)
    @account = add_account("Everyday", opened_on: Date.new(2026, 1, 1), starting_balance: "6000")
    @token = make_token(scopes: "tuppence:read tuppence:buckets").plaintext_token
  end

  test "they need the owner to have said yes" do
    @token = make_token(scopes: "tuppence:read tuppence:change_plans").plaintext_token
    {"list_buckets" => {}, "work_out_saving" => {cost_minor_units: 1, currency: "DKK", by: "2027-04-01"}, "change_buckets" => {add: [{name: "Holiday"}]}}.each do |tool, arguments|
      assert_match(/hasn't let you look after their buckets/, refused(tool, **arguments))
    end
    assert_empty Bucket.all
  end

  test "a holiday in April: working it out, making the bucket, and what that leaves" do
    plan = start_plan
    add_account("Rainy day", kind: "savings", opened_on: Date.new(2026, 1, 1), starting_balance: "500")
    add_account("Abroad", currency: "GBP", opened_on: Date.new(2026, 1, 1), starting_balance: "900")
    plan.lines.create!(kind: "other", name: "Dentist", account: @account, amount: "2000")

    saving = use("work_out_saving", cost_minor_units: 4000_00, currency: "DKK", by: "2027-04-01")
    assert_equal [4, "1,000.00kr", "now"], [saving["times"], saving.dig("each_time", "formatted"), saving["first_time"]]
    assert_equal %w[2027-01-29 2027-02-26 2027-03-31], saving["paydays"]
    everyday, rainy = saving["accounts"]
    assert_equal ["Everyday", true, "4,000.00kr", "3,000.00kr"], [everyday["name"], everyday["enough_now"], everyday.dig("spare_in_plan", "formatted"), everyday.dig("spare_afterwards", "formatted")]
    assert_equal ["Rainy day", false, nil], [rainy["name"], rainy["enough_now"], rainy["spare_in_plan"]]
    assert_empty Bucket.all

    sum = {account: "Everyday", minor_units: 1000_00, currency: "DKK"}
    answer = use("change_buckets", add: [{name: "Holiday", emoji: "🏝️", start: [sum], monthly: [sum]}])
    bucket = answer["buckets"].sole
    assert_equal ["Holiday", ["1,000.00kr"], "1,000.00kr"], [bucket["name"], bucket["totals"].pluck("formatted"), bucket["monthly"].sole.dig("amount", "formatted")]
    assert_equal "3,000.00kr", answer["accounts"].find { |account| account["name"] == "Everyday" }.dig("spare_in_plan", "formatted")

    # Each payday's plan puts in the rest, so there's enough in time.
    [[Date.new(2027, 1, 29), Date.new(2027, 2, 26)], [Date.new(2027, 2, 26), Date.new(2027, 3, 31)], [Date.new(2027, 3, 31), Date.new(2027, 4, 30)]].each do |day, payday|
      travel_to day.noon
      Plan.start(owner, account_ids: [@account.id], ends_on: payday)
    end
    @token = make_token(scopes: "tuppence:read tuppence:buckets").plaintext_token
    assert_equal ["4,000.00kr"], use("list_buckets")["buckets"].sole["totals"].pluck("formatted")
  end

  test "without a plan, the next one puts in the first amount" do
    saving = use("work_out_saving", cost_minor_units: 1000_01, already_saved_minor_units: 100_00, currency: "DKK", by: "2027-02-01")
    assert_equal ["with_next_plan", 2, 451_00], [saving["first_time"], saving["times"], saving.dig("each_time", "minor_units")]
    assert_nil saving["accounts"].sole["spare_in_plan"]
  end

  test "paydays come from the owner's pay, if it's regular" do
    [7, 8, 9, 10, 11, 12].each { |month| add_movement("income", "20000", account: @account, description: "Example Employer", date: Date.new(2026, month, 15)) }
    saving = use("work_out_saving", cost_minor_units: 4000_00, currency: "DKK", by: "2027-04-15")
    assert_equal %w[2027-01-15 2027-02-15 2027-03-15], saving["paydays"]
  end

  test "days that make no sense are explained" do
    {"2027-01-01" => /after today/, "2099-01-01" => /too far away/, "2027-02-31" => /real ones/}.each do |by, words|
      assert_match words, refused("work_out_saving", cost_minor_units: 1, currency: "DKK", by:)
    end
  end

  test "changing one and moving money, which the owner can undo" do
    holiday, presents = %w[Holiday Presents].map { |name| owner.buckets.create!(name:) }
    BucketMove.new(bucket: holiday, account_id: @account.id, amount: "500").save
    use "change_buckets", change: [{id: presents.id, name: "Gifts", monthly: [sum(300_00)]}], move: [{**sum(200_00), from_bucket: holiday.id, to_bucket: presents.id}, {**sum(50_00), from_bucket: presents.id}]
    assert_equal [300_00, 150_00], [inside(holiday), inside(presents)]

    sign_in_as_owner
    get buckets_url
    assert_select "#changes"
    assert_select ".money-row__what", /Renamed Presents to Gifts\. Gifts now gets 300\.00kr per month from Everyday.*Moved 200\.00kr from Holiday to Gifts, in Everyday.*Took 50\.00kr out of Gifts/m
    delete bucket_change_url(BucketChange.sole)
    assert_equal [500_00, 0, "Presents", 0], [inside(holiday), inside(presents), presents.reload.name, presents.amounts.count]
    get buckets_url
    assert_select "button", text: "Undo…", count: 0
  end

  test "an app can set a goal, change it and take it away, and the owner can undo that" do
    use "change_buckets", add: [{name: "Holiday", goal: {minor_units: 4000_00, currency: "DKK"}, start: [sum(1000_00)]}]
    goal = use("list_buckets")["buckets"].sole["goal"]
    assert_equal ["4,000.00kr", "1,000.00kr", "3,000.00kr", 25], [*goal.values_at("amount", "saved", "still_to_save").pluck("formatted"), goal["percent"]]
    bucket = owner.buckets.sole
    use "change_buckets", change: [{id: bucket.id, goal: {minor_units: 5000_00, currency: "DKK"}}]
    assert_not use("change_buckets", change: [{id: bucket.id, goal: {minor_units: 0, currency: "DKK"}}])["buckets"].sole.key?("goal")
    added, raised, removed = BucketChange.order(:id).to_a
    assert_equal ["Added Holiday, with a goal of 4,000.00kr", "Holiday now has a goal of 5,000.00kr", "Holiday no longer has a goal"], [added, raised, removed].map { |change| change.words.first }
    assert_not raised.undo
    assert removed.undo
    assert_equal 5000_00, bucket.reload.goal.minor_units
    assert raised.undo
    assert_equal 4000_00, bucket.reload.goal.minor_units
    assert added.undo
    assert_empty Bucket.all
  end

  test "a goal comes back even if its account has been closed since" do
    abroad = add_account("Abroad", currency: "GBP")
    bucket = owner.buckets.create!(name: "Holiday", goal: Money.new(minor_units: 400_00, currency: "GBP"))
    use "change_buckets", change: [{id: bucket.id, goal: {minor_units: 4000_00, currency: "DKK"}}]
    assert abroad.close
    assert BucketChange.sole.undo
    assert_equal "£400.00", bucket.reload.goal.to_s
  end

  test "a bucket that an app added before there were goals can be undone until it has one" do
    use "change_buckets", add: [{name: "Holiday"}]
    change = BucketChange.sole
    change.update!(items: change.items.map { |item| item.merge("after" => item["after"].except("goal")) })
    bucket = owner.buckets.sole
    bucket.update!(goal: Money.new(minor_units: 1, currency: "DKK"))
    assert_not change.undoable?
    bucket.update!(goal: nil)
    assert change.undo
  end

  test "a new bucket can be undone until it's been used" do
    2.times { |index| use "change_buckets", add: [{name: "Bucket #{index}", start: [sum(100_00)], monthly: [sum(10_00)]}] }
    first, second = BucketChange.order(:id).to_a
    BucketMove.new(bucket: owner.buckets.find_by!(name: "Bucket 0"), account_id: @account.id, amount: "30", way: "out").save
    assert_not first.undo
    assert second.undo
    assert_equal ["Bucket 0"], owner.buckets.pluck(:name)
    assert_equal 70_00, inside(owner.buckets.sole)
  end

  test "money that has been taken out since can't be taken back" do
    bucket = owner.buckets.create!(name: "Holiday")
    use "change_buckets", move: [{**sum(100_00), to_bucket: bucket.id}]
    BucketMove.new(bucket:, account_id: @account.id, amount: "60", way: "out").save
    sign_in_as_owner
    delete bucket_change_url(BucketChange.sole)
    assert_match(/can't undo that any more/, flash[:alert])
    assert_equal 40_00, inside(bucket)
  end

  test "a name that's used again can't be given back" do
    bucket = owner.buckets.create!(name: "Holiday")
    use "change_buckets", change: [{id: bucket.id, name: "Italy"}]
    other = owner.buckets.create!(name: "holiday")
    sign_in_as_owner
    get buckets_url
    assert_select "button", text: "Undo…", count: 0
    delete bucket_change_url(BucketChange.sole)
    assert_match(/can't undo that any more/, flash[:alert])
    assert_equal "Italy", bucket.reload.name
    other.destroy!
    assert BucketChange.sole.undo
    assert_equal "Holiday", bucket.reload.name
  end

  test "moved money can't go back once one of the buckets has gone" do
    holiday, presents = %w[Holiday Presents].map { |name| owner.buckets.create!(name:) }
    BucketMove.new(bucket: holiday, account_id: @account.id, amount: "500").save
    use "change_buckets", move: [{**sum(100_00), from_bucket: holiday.id, to_bucket: presents.id}]
    use "change_buckets", move: [{**sum(50_00), to_bucket: presents.id}]
    presents.destroy!
    assert_equal [false, false], BucketChange.all.map(&:undo)
    assert_equal 400_00, inside(holiday)
  end

  test "money that was taken out can only go back while it's spare" do
    holiday, presents = %w[Holiday Presents].map { |name| owner.buckets.create!(name:) }
    BucketMove.new(bucket: holiday, account_id: @account.id, amount: "6000").save
    use "change_buckets", move: [{**sum(500_00), from_bucket: holiday.id}]
    change = BucketChange.sole
    BucketMove.new(bucket: presents, account_id: @account.id, amount: "500").save
    assert_not change.undo
    BucketMove.new(bucket: presents, account_id: @account.id, amount: "500", way: "out").save
    assert change.undo
    assert_equal 6000_00, inside(holiday)
  end

  test "taking out what was spent already can be undone" do
    bucket = owner.buckets.create!(name: "Holiday")
    BucketMove.new(bucket:, account_id: @account.id, amount: "6000").save
    add_movement("spending", "500", account: @account, description: "Example Travel", date: Date.current)
    use "change_buckets", move: [{**sum(500_00), from_bucket: bucket.id}]
    assert BucketChange.sole.undo
    assert_equal 6000_00, inside(bucket)
  end

  test "what a bucket has in a closed account can be taken out, but nothing can go in" do
    old = add_account("Old savings", kind: "savings", opened_on: Date.new(2026, 1, 1), starting_balance: "500")
    bucket = owner.buckets.create!(name: "Holiday")
    BucketMove.new(bucket:, account_id: old.id, amount: "500").save
    add_movement("spending", "500", account: old, description: "Example Travel", date: Date.current)
    assert old.close
    from_old = {**sum(500_00), account: "Old savings"}
    assert_equal "Old savings", use("list_buckets")["buckets"].sole["in_accounts"].sole["account"]
    assert_match(/no open account/, refused("change_buckets", move: [{**from_old, to_bucket: bucket.id}]))
    assert_empty use("change_buckets", move: [{**from_old, from_bucket: bucket.id}])["buckets"].sole["in_accounts"]
  end

  test "an app that may only change the plan can't see or change what goes in buckets" do
    owner.buckets.create!(name: "Holiday").amounts.create!(account: @account, minor_units: 400_00)
    line = Plan.start(owner, account_ids: [@account.id], ends_on: Date.new(2027, 1, 29)).lines.find_by!(kind: "bucket")
    @token = make_token(scopes: "tuppence:read tuppence:change_plans").plaintext_token
    answer = use("show_plan")
    assert_equal ["A bucket", 400_00], answer["items"].find { |item| item["id"] == line.id }.then { |item| [item["name"], item.dig("amount", "minor_units")] }
    assert_no_match "Holiday", answer.to_json
    [{remove: [line.id]}, {change: [{id: line.id, minor_units: 1}]}].each do |arguments|
      words = refused("change_plan", **arguments)
      assert_match(/only for apps that they let look after those/, words)
      assert_no_match "Holiday", words
    end
    assert_equal 400_00, inside(Bucket.sole)

    @token = make_token(scopes: "tuppence:read tuppence:change_plans tuppence:buckets").plaintext_token
    assert_includes use("show_plan")["items"].pluck("name"), "Holiday"
    use "change_plan", change: [{id: line.id, minor_units: 100_00}]
    assert_equal 100_00, inside(Bucket.sole)
  end

  test "if one part has a problem, nothing is changed" do
    bucket = owner.buckets.create!(name: "Holiday")
    good = {name: "Presents", start: [sum(100_00)]}
    {
      {} => /say what to add/,
      {add: [good, {name: "holiday"}]} => /already used by another bucket/,
      {add: [{**good, goal: {minor_units: 1, currency: "GBP"}}]} => /Goal needs an open account in GBP/,
      {add: [good, {name: "Big", start: [sum(5900_01)]}]} => /only has 5,900\.00kr that isn't in a bucket/,
      {add: [{**good, emoji: "ok"}]} => /one emoji/,
      {add: [{**good, monthly: [{account: "Everyday", minor_units: 1, currency: "GBP"}]}]} => /is in DKK, not GBP/,
      {add: [{**good, monthly: [sum(1), sum(2)]}]} => /only be there once/,
      {add: [good], change: [{id: 0, name: "X"}]} => /no bucket with the id 0/,
      {add: [good], change: [{id: bucket.id}]} => /say what to change/,
      {add: [good], move: [sum(1)]} => /needs a from_bucket/,
      {add: [good], move: [{**sum(1), from_bucket: bucket.id}]} => /nothing in Everyday/,
      {add: [good], move: [{**sum(1), account: "Nowhere", to_bucket: bucket.id}]} => /no open account/
    }.each { |arguments, words| assert_match words, refused("change_buckets", **arguments) }
    assert_equal ["Holiday"], Bucket.pluck(:name)
    assert_empty BucketEntry.all
    assert_empty BucketChange.all
  end

  test "account numbers stay hidden" do
    owner.buckets.create!(name: "For 12345678")
    assert_equal "For [number hidden]", use("list_buckets")["buckets"].sole["name"]
    assert_no_match "12345678", refused("change_buckets", add: [{name: "for 12345678"}])
  end

  private

  def start_plan
    Plan.start(owner, account_ids: [@account.id], ends_on: Date.new(2027, 1, 29)).tap { |plan| plan.lines.destroy_all }.reload
  end

  def sum(minor_units) = {account: "Everyday", minor_units:, currency: "DKK"}

  def inside(bucket) = BucketMoney.new(User.find(owner.id)).in_account(bucket, @account).minor_units

  def use(tool, **)
    result = ask(tool, **)
    assert_not result["isError"], result["content"]
    result["structuredContent"]
  end

  def refused(tool, **)
    result = ask(tool, **)
    assert result["isError"]
    result["content"].sole["text"]
  end

  def ask(tool, **arguments)
    post "/mcp", params: {jsonrpc: "2.0", id: 1, method: "tools/call", params: {name: tool, arguments:}}.to_json,
      headers: {"Content-Type" => "application/json", "Accept" => "application/json, text/event-stream", "Authorization" => "Bearer #{@token}"}
    assert_response :success
    response.parsed_body.fetch("result")
  end
end
