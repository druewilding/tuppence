require "test_helper"

class BucketsTest < ActionDispatch::IntegrationTest
  include LedgerHelpers

  setup do
    sign_in_as_owner
    @account = add_account(starting_balance: "1000")
    @abroad = add_account("Abroad", currency: "GBP", starting_balance: "100")
    @presents = owner.accounts.categories.find_by!(name: "Presents")
  end

  test "adding one, with money in two currencies" do
    get buckets_url
    assert_select "p", "You don't have any buckets yet."
    get new_bucket_url
    params = {sent_key: "one", bucket: {name: "Presents", emoji: "", category_id: @presents.id}, amounts: {@account.id => {start: "200", monthly: "40"}, @abroad.id => {start: "15", monthly: ""}}}
    # Sending it again makes no other one.
    2.times { post buckets_url, params: }
    bucket = owner.buckets.sole
    assert_equal [[@account.id, 40_00]], bucket.amounts.pluck(:account_id, :minor_units)
    get bucket_url(bucket)
    assert_select ".plan-tile dd", 2
    assert_select ".plan-tile dd", "200.00kr"
    assert_select ".plan-tile dd", "£15.00"
    assert_select "p", "Each new plan puts in 40.00kr per month from Everyday."
    get buckets_url
    assert_select ".klods-list a[href=?]", bucket_path(bucket), text: /Presents.*200\.00kr.*£15\.00/m
  end

  test "amounts that make no sense, or aren't there, stay on the page" do
    post buckets_url, params: {bucket: {name: "", emoji: "", category_id: ""}, amounts: {@account.id => {start: "1000.01", monthly: "lots"}, "junk" => "x"}}
    assert_response :unprocessable_content
    assert_select "[aria-invalid]", minimum: 2
    assert_select "input[value='lots']"
    assert_select ".plan-problem", /only has 1,000\.00kr that isn't in a bucket/
    assert_empty Bucket.all
  end

  test "putting money in and taking it out" do
    bucket = owner.buckets.create!(name: "Tattoos")
    get new_bucket_move_url(bucket)
    assert_response :success
    2.times { post bucket_moves_url(bucket), params: {sent_key: "a", bucket_move: {way: "in", amount: "300", account_id: @account.id}} }
    assert_equal 300_00, bucket.entries.sole.minor_units
    post bucket_moves_url(bucket), params: {sent_key: "b", bucket_move: {way: "out", amount: "300.01", account_id: @account.id}}
    assert_response :unprocessable_content
    post bucket_moves_url(bucket), params: {sent_key: "b", bucket_move: {way: "out", amount: "100", account_id: @account.id}}
    assert_redirected_to bucket_url(bucket)
    assert_equal "Took 100.00kr out of Tattoos.", flash[:notice]
  end

  test "changing and removing one" do
    bucket = owner.buckets.create!(name: "Presents", category: @presents)
    bucket.amounts.create!(account: @account, minor_units: 40_00)
    get edit_bucket_url(bucket)
    assert_select "input[value='40.00']"
    assert_select "option[selected][value='#{@presents.id}']"
    patch bucket_url(bucket), params: {bucket: {name: "Gifts", emoji: "🎁", category_id: @presents.id}, amounts: {@account.id => {monthly: "", start: "500"}}}
    assert_redirected_to bucket_url(bucket)
    assert_equal ["Gifts", 0, 0], [bucket.reload.name, bucket.amounts.count, bucket.entries.count]
    delete bucket_url(bucket)
    assert_empty Bucket.all
  end

  test "it says when the plan keeps money for the same thing, and when the bucket's money is somewhere else" do
    plan = Plan.start(owner, account_ids: [@account.id], ends_on: 20.days.from_now.to_date)
    plan.lines.create!(kind: "category", name: "Presents", category: @presents, account: @account, amount: "50")
    saving = add_account("Rainy day", kind: "savings", starting_balance: "500")
    bucket = owner.buckets.create!(name: "Presents", category: @presents)
    bucket.entries.create!(account: saving, minor_units: 200_00, name: "Put in", made_on: Date.current)
    travel 1.minute
    add_movement("spending", "80", account: @account, category_id: @presents.id)

    get bucket_url(bucket)
    assert_select "[role=note]", /Your plan has 50\.00kr for Presents too/
    assert_select "button", "I've moved 80.00kr"
    post even_out_bucket_url(bucket), params: {account_id: @account.id}
    get bucket_url(bucket)
    assert_select "button", text: /I've moved/, count: 0
    assert_select ".plan-tile dd", "120.00kr"
  end

  test "a plan shows what it puts in, and what was there already" do
    bucket = owner.buckets.create!(name: "Tattoos")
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
  end

  test "someone else's can't be reached" do
    other = User.create!(passkey_handle: "someone").buckets.create!(name: "Theirs")
    [bucket_url(other), edit_bucket_url(other), new_bucket_move_url(other)].each do |url|
      get url
      assert_response :not_found
    end
  end
end
