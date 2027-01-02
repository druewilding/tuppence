require "test_helper"

class ToSortTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include BankHelpers

  setup do
    sign_in_as_owner
    @account = add_account
    @fun = category("Fun")
  end

  test "lists everything without a category, from any month" do
    old = add_movement("spending", "10", account: @account, description: "Old snack", date: 5.months.ago.to_date)
    new = add_movement("income", "20", account: @account, description: "Found it")
    add_movement("spending", "30", account: @account, description: "Cinema", category_id: @fun.id)
    get to_sort_index_url

    assert_select "#to-sort-list strong", 2
    assert_select "details:not([open]) summary", "Your AI app can help"
    assert_select "details .klods-chat__line--you", ToSortHelper::ASKS.size
    assert_select "details a[href=?]", rules_path
    assert_select ".mascot--happy", 0
    assert_select "#to-sort-list li:first-child", /Found it/
    assert_select "#to-sort-count", "2"
    assert_select "#to-sort-#{old.id} optgroup", 0
    assert_select "#to-sort-#{new.id} optgroup[label=Refunds]"
    assert_select "#to-sort-list select[required] > option[value='']:first-child", text: "Choose a category", count: 2
  end

  test "sorting one makes no rule, and rules leave it alone" do
    movement = add_movement("spending", "10", account: @account, description: "Example Shop")
    sort movement, @fun
    assert_equal [@fun, 10_00, "Example Shop"], [movement.reload.category, movement.money_entries.sole.money.abs.minor_units, movement.description]
    assert_select "turbo-stream[action=remove][target=to-sort-#{movement.id}]"
    assert_select "turbo-stream[target=to-sort-count]", ""
    assert_match "Nothing left to sort", response.body
    assert_match "mascot--happy", response.body
    get to_sort_index_url
    assert_select "#to-sort .mascot--happy"
    assert_select "summary", text: "Your AI app can help", count: 0
    assert_equal 0, CategoryRule.count

    owner.category_rules.new(words: "example", category: category("Groceries")).change({})
    assert_equal @fun, movement.reload.category
    assert_ledger_balances
  end

  test "money in can be a refund, or from an account that Tuppence can't see" do
    unseen = owner.accounts.create!(kind: "unseen", name: "Elsewhere")
    refund, transfer = %w[Refund Transfer].map { |description| add_movement("income", "10", account: @account, description:) }
    sort refund, @fun
    assert_predicate refund.reload, :refund?
    assert_match "Put Refund in Fun as a refund.", response.body
    sort transfer, unseen
    assert_equal unseen, transfer.reload.category
    assert_ledger_balances
  end

  test "one side of a transfer isn't here while it waits for the other, unless the owner has said it isn't one" do
    savings = add_account("Savings")
    waiting = from_bank("-500", "To Savings")
    from_bank("-20", "Example Shop")
    get to_sort_index_url
    assert_select "#to-sort-list strong", 2

    rule = owner.transfer_rules.create!(from_account: @account, to_account: savings, leaving_words: waiting.bank_transactions.sole.payment.kind_of_words, arriving_words: "from everyday", accepted: true)
    get to_sort_index_url
    assert_select "#to-sort-list strong", text: "Example Shop", count: 1
    assert_select "#to-sort-count", "1"
    assert_equal ["Example Shop"], PayeeSummary.new(owner, uncategorised_only: true, show_names: true).payees.map(&:name)
    assert_equal ["Example Shop"], PayeeSummary.unsorted(owner).map(&:name)
    assert_equal ["Example Shop", "To Savings"], PayeeSummary.unsorted(owner, one_sided: true).map(&:name).sort
    get transfers_url
    assert_select "strong", "To Savings"
    get root_url
    assert_select "strong", "1 payment to sort"

    # However many there are, they're all on the Transfers page.
    others = Array.new(12) { from_bank("-500", "To Savings") }
    get transfers_url
    [waiting, *others].each { |movement| assert_select "a[href=?]", edit_movement_path(movement) }
    get to_sort_index_url
    assert_select "#to-sort-count", "1"

    sort owner.movements.find_by!(description: "Example Shop"), @fun
    assert_match "Nothing left to sort", response.body

    # Kept apart from a payment that wasn't its other side.
    waiting.bank_transactions.sole.update!(kept_apart_from: [0])
    get to_sort_index_url
    assert_select "#to-sort-#{waiting.id}"
    waiting.bank_transactions.sole.update!(kept_apart_from: [])
    rule.undo
    get to_sort_index_url
    assert_select "#to-sort-#{waiting.id}"
  end

  test "it works without Turbo, and in a closed account" do
    movement = add_movement("spending", "10", account: @account, description: "Snack")
    add_movement("income", "10", account: @account, category_id: category("Salary").id)
    assert @account.reload.close
    patch to_sort_url(movement), params: {category_id: @fun.id}
    assert_redirected_to to_sort_index_url
    assert_equal "Put Snack in Fun.", flash[:notice]
    assert_equal @fun, movement.reload.category
  end

  test "choices that can't work change nothing, and say why" do
    movement = add_movement("spending", "10", account: @account, description: "Snack")
    stranger = User.create!(passkey_handle: "someone-else")
    ["", category("Salary").id, @account.id, stranger.accounts.categories.first.id, 0].each do |id|
      patch to_sort_url(movement), params: {category_id: id}, as: :turbo_stream
      assert_redirected_to to_sort_index_url
      assert_predicate flash[:alert], :present?
      assert_predicate movement.reload.category, :uncategorised?
    end

    theirs = add_movement("spending", "5", account: add_account(user: stranger), user: stranger)
    patch to_sort_url(theirs), params: {category_id: @fun.id}
    assert_match(/isn't here/, flash[:alert])
    moved = add_movement("transfer", "5", account: @account, to_account_id: add_account("Savings").id)
    patch to_sort_url(moved), params: {category_id: @fun.id}
    assert_match(/transfer now/, flash[:alert])
  end

  test "a long list only shows the newest, and fills up as it's sorted" do
    most = ToSortController::MOST
    movements = Array.new(most + 1) { |index| add_movement("spending", "1", account: @account, description: "Snack #{index}") }
    get to_sort_index_url
    assert_select "#to-sort-list strong", most
    assert_select "#to-sort-#{movements.first.id}", 0
    sort movements.last, @fun
    assert_select "turbo-stream[action=append][target=to-sort-list]", /Snack 0/
    sort movements[-2], @fun
    assert_select "turbo-stream[action=append]", 0
  end

  test "a long list has pages, and each one fills up as it's sorted" do
    most = ToSortController::MOST
    movements = Array.new(most * 2 + 1) { |index| add_movement("spending", "1", account: @account, description: "Snack #{index}") }
    get to_sort_index_url
    assert_select ".klods-pagination ~ #to-sort-list"
    assert_select ".klods-pagination__current", "Page 1 of 3"
    assert_select ".klods-pagination a[rel=prev]", 0
    assert_select ".klods-pagination a[rel=next][href=?]", to_sort_index_path(page: 2)

    get to_sort_index_url(page: 2)
    assert_select "#to-sort-list li:first-child", /Snack #{most}/
    assert_select ".klods-pagination a[rel=prev][href=?]", to_sort_index_path
    assert_select "#to-sort-list input[name=page][value='2']", most
    sort movements[most], @fun, page: 2
    assert_select "turbo-stream[action=append][target=to-sort-list]", /Snack 0/

    # The last page has gone by now, so its address shows the one before.
    get to_sort_index_url(page: 99)
    assert_select ".klods-pagination__current", "Page 2 of 2"
    assert_select "#to-sort-list ~ .to-sort__more a[href=?]", to_sort_index_path, text: "See the rest"
    # Even when the others would fill the pages before exactly, what's still on this one stays.
    movements.first(most - 1).each { |movement| assert movement.destroy }
    sort movements[most - 1], @fun, page: 2
    assert_select "turbo-stream[target=to-sort]", 0
    patch to_sort_url(movements.last), params: {category_id: "", page: 2}
    assert_redirected_to to_sort_index_url(page: 2)
    ["-3", "x", "9" * 30].each do |page|
      get to_sort_index_url(page:)
      assert_response :success
    end
  end

  private

  def from_bank(amount, name)
    payment = BankPayment.new(bank_payment(amount, name), "DKK")
    add_movement("spending", payment.money.abs.to_plain_s, account: @account, description: name).tap do |movement|
      @account.bank_transactions.create!(movement:, date: payment.date, minor_units: payment.money.minor_units, details: payment.details)
    end
  end

  def category(name) = owner.accounts.categories.find_by!(name:)

  def sort(movement, category, page: nil)
    patch to_sort_url(movement), params: {category_id: category.id, page:}.compact, headers: {"Accept" => "text/vnd.turbo-stream.html"}
    assert_response :success
  end
end
