require "test_helper"

class BucketsTest < ActionDispatch::IntegrationTest
  include LedgerHelpers

  setup do
    sign_in_as_owner
    @account = add_account(starting_balance: "1000")
    @abroad = add_account("Abroad", currency: "GBP", starting_balance: "100")
  end

  test "adding one, with money in two currencies" do
    get buckets_url
    assert_select ".bucket-start .bucket", 4
    assert_select ".bucket-start a[href=?]", new_bucket_path(idea: "holiday")
    get new_bucket_url
    params = {sent_key: "one", bucket: {name: "Presents", emoji: ""}, amounts: {@account.id => {start: "200", monthly: "40"}, @abroad.id => {start: "15", monthly: ""}}}
    # Sending it again makes no other one.
    2.times { post buckets_url, params: }
    bucket = owner.buckets.sole
    assert_equal [[@account.id, 40_00]], bucket.amounts.pluck(:account_id, :minor_units)
    get bucket_url(bucket)
    assert_select ".bucket-panel text", "200kr"
    assert_select ".bucket-panel dd", "£15"
    assert_select "p", "Each new plan puts in 40kr per month from Everyday."
    get buckets_url
    assert_select "a.bucket-card[href=?]", bucket_path(bucket), text: /Presents.*200kr.*£15/m
  end

  test "amounts that make no sense, or aren't there, stay on the page" do
    post buckets_url, params: {bucket: {name: "", emoji: ""}, amounts: {@account.id => {start: "1000.01", monthly: "lots"}, "junk" => "x"}}
    assert_response :unprocessable_content
    assert_select "[aria-invalid]", minimum: 2
    assert_select "input[value='lots']"
    assert_select ".plan-problem", /only has 1,000\.00kr that isn't in a bucket/
    assert_empty Bucket.all
  end

  test "a goal fills the bucket with money in its own currency" do
    post buckets_url, params: {bucket: {name: "Holiday", emoji: ""}, goal: {amount: "400", currency: "DKK"}, amounts: {@account.id => {start: "100"}, @abroad.id => {start: "50"}}}
    bucket = owner.buckets.sole
    get bucket_url(bucket)
    assert_select ".bucket-panel__note", "25% full, with 300kr to go."
    assert_select ".bucket-panel__note", "This doesn't count, as the goal is in Danish kroner."
    assert_select ".bucket--no-goal", 0
    get buckets_url
    assert_select ".bucket-card", /Goal: 400kr.*100kr.*and £50.*25%/m

    {"lots" => /look like an amount/, "0" => /more than zero/, "-5" => /more than zero/, "99999999999999999" => /amount|too much/}.each do |amount, words|
      patch bucket_url(bucket), params: {bucket: {name: "Holiday", emoji: ""}, goal: {amount:, currency: "DKK"}}
      assert_response :unprocessable_content
      assert_select "#goal_help .plan-problem", words
      assert_select "#goal_amount[value=?]", amount
    end
    # A page from before there were goals doesn't say anything about one.
    patch bucket_url(bucket), params: {bucket: {name: "Italy", emoji: ""}}
    assert_equal "400.00kr", bucket.reload.goal.to_s
    patch bucket_url(bucket), params: {bucket: {name: "Italy", emoji: ""}, goal: {amount: "40", currency: "GBP"}}
    get bucket_url(bucket)
    assert_select ".bucket-panel__note", /You've got there!/
    # It has £50 by now, which is more than its goal, so it's only full.
    get buckets_url
    assert_select ".bucket-card__percent", "Full!"
    assert_select ".bucket-card .bucket__fill[y='6.0']", 1
    patch bucket_url(bucket), params: {bucket: {name: "Italy", emoji: ""}, goal: {amount: "", currency: "GBP"}}
    assert_nil bucket.reload.goal
    get bucket_url(bucket)
    assert_select ".bucket--no-goal"
  end

  test "without an open account there's nothing to have a goal in" do
    bucket = owner.buckets.create!(name: "Holiday")
    owner.accounts.update_all(closed_on: Date.current)
    get edit_bucket_url(bucket)
    assert_select "#goal_amount", 0
    assert_select "#goal_help", /when you have an open account/
    # From a page that was open before then.
    [{amount: "400"}, {amount: "400", currency: "DKK"}].each do |goal|
      patch bucket_url(bucket), params: {bucket: {name: "Italy", emoji: ""}, goal:}
      assert_response :unprocessable_content
      assert_select "#goal_help .plan-problem", "This needs an open account with money in it."
    end
    patch bucket_url(bucket), params: {bucket: {name: "Italy", emoji: ""}}
    assert_equal ["Italy", nil], [bucket.reload.name, bucket.goal]
  end

  test "a goal is never saved in another currency than the one that was chosen" do
    bucket = owner.buckets.create!(name: "Holiday")
    @abroad.update_columns(closed_on: Date.current)
    patch bucket_url(bucket), params: {bucket: {name: "Holiday", emoji: ""}, goal: {amount: "400", currency: "GBP"}}
    assert_response :unprocessable_content
    assert_select "#goal_help .plan-problem", /was in a currency that none of your open accounts have/
    assert_select "#goal_amount[value='400']"
    # The page says which one it shows, even when there's no choice.
    assert_select "input[type=hidden][name='goal[currency]'][value=DKK]"
    assert_nil bucket.reload.goal
  end

  test "putting money in and taking it out" do
    bucket = owner.buckets.create!(name: "Holiday")
    {in: "Put money in", out: "Take money out"}.each do |way, words|
      get new_bucket_move_url(bucket, way:)
      assert_select "h1", words
      assert_select "input[name='bucket_move[way]'][value=?]", way.to_s
    end
    2.times { post bucket_moves_url(bucket), params: {sent_key: "a", bucket_move: {way: "in", amount: "300", account_id: @account.id}} }
    assert_equal 300_00, bucket.entries.sole.minor_units
    post bucket_moves_url(bucket), params: {sent_key: "b", bucket_move: {way: "out", amount: "300.01", account_id: @account.id}}
    assert_response :unprocessable_content
    post bucket_moves_url(bucket), params: {sent_key: "b", bucket_move: {way: "out", amount: "100", account_id: @account.id}}
    assert_redirected_to bucket_url(bucket)
    assert_equal "Took 100.00kr out of Holiday.", flash[:notice]
  end

  test "changing and removing one" do
    bucket = owner.buckets.create!(name: "Presents")
    bucket.amounts.create!(account: @account, minor_units: 40_00)
    get edit_bucket_url(bucket)
    assert_select "input[value='40.00']"
    patch bucket_url(bucket), params: {bucket: {name: "Gifts", emoji: "🎁"}, amounts: {@account.id => {monthly: "", start: "500"}}}
    assert_redirected_to bucket_url(bucket)
    assert_equal ["Gifts", 0, 0], [bucket.reload.name, bucket.amounts.count, bucket.entries.count]
    delete bucket_url(bucket)
    assert_empty Bucket.all
  end

  test "a plan shows what it puts in, and what was there already" do
    bucket = owner.buckets.create!(name: "Holiday")
    bucket.amounts.create!(account: @account, minor_units: 40_00)
    bucket.entries.create!(account: @account, minor_units: 100_00, name: "Put in", made_on: Date.current)
    plan = Plan.start(owner, account_ids: [@account.id], ends_on: 20.days.from_now.to_date)
    get plan_url(plan)
    assert_select ".plan-tile", /Put in buckets.*40\.00kr/m
    assert_select ".plan-note", /100\.00kr of what's in the account was in buckets already/
    assert_select ".plan-line a[href=?]", bucket_path(bucket)
    get edit_plan_url(plan)
    line = plan.lines.where(kind: "bucket").sole
    assert_select "#line_#{line.id} input[type=checkbox]", 0
    assert_select ".plan-left__account strong", "860.00kr"
    assert_select "#line_#{line.id} button", 1
    assert_select "#line_#{line.id} input[readonly]", 0

    # Once it's over, that can only be changed in the bucket.
    travel_to (plan.ends_on + 1).noon
    sign_in_as_owner
    get edit_plan_url(plan)
    assert_select "#line_#{line.id} button", 0
    assert_select "#line_#{line.id} input[readonly]", 1
  end

  test "someone else's can't be reached" do
    other = User.create!(passkey_handle: "someone").buckets.create!(name: "Theirs")
    [bucket_url(other), edit_bucket_url(other), new_bucket_move_url(other)].each do |url|
      get url
      assert_response :not_found
    end
  end
end
