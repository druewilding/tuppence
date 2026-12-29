require "test_helper"

class UnseenAccountsTest < ActionDispatch::IntegrationTest
  include LedgerHelpers

  setup do
    sign_in_as_owner
    @account = add_account
  end

  test "adding, changing and removing one" do
    post unseen_accounts_url, params: {unseen_account: {name: "", emoji: "🐷"}}
    assert_response :unprocessable_content
    post unseen_accounts_url, params: {unseen_account: {name: "Holiday savings", emoji: "🐷"}}
    other = owner.accounts.unseen.sole
    assert_redirected_to unseen_account_url(other)

    payment = add_movement("spending", "120", account: @account, description: "To holiday")
    get unseen_account_url(other)
    assert_select "button", "Make a rule"
    post rules_url, params: {rule: {words: "to holiday", category_id: other.id, at_least_text: "", at_most_text: ""}}
    assert_redirected_to unseen_account_url(other)
    follow_redirect!
    assert_select "td", /120.00 DKK/
    assert_select "a[href='#{edit_movement_path(payment)}']"
    get transfers_url
    assert_select "a[href='#{unseen_account_path(other)}']", /Holiday savings/

    get edit_unseen_account_url(other)
    assert_response :success
    patch unseen_account_url(other), params: {unseen_account: {name: "Holidays", emoji: ""}}
    assert_equal "Holidays", other.reload.name
    delete unseen_account_url(other)
    assert_redirected_to transfers_url
    assert_predicate payment.reload.category, :uncategorised?
  end

  test "one payment can be put there by hand" do
    other = owner.accounts.create!(kind: "unseen", name: "Holiday savings")
    payment = add_movement("spending", "120", account: @account)
    get edit_movement_url(payment)
    assert_select "optgroup[label=\"Accounts I can't see\"] option", /Holiday savings/

    details = {description: "Something", date: payment.date, account_id: @account.id, amount: "120", category_id: other.id, category_was: ""}
    patch movement_url(payment), params: {kind: "spending", movement: details}
    assert_equal other, payment.reload.category
    get movements_url
    assert_select "small", /Holiday savings/
  end

  test "other pages don't mistake it for an account or a category, and someone else's isn't found" do
    other = owner.accounts.create!(kind: "unseen", name: "Holiday savings")
    [account_url(other), category_url(other), unseen_account_url(@account), unseen_account_url(owner.accounts.categories.first)].each do |address|
      get address
      assert_response :not_found, address
    end
    [accounts_url, categories_url].each do |address|
      get address
      assert_select "a", text: /Holiday savings/, count: 0
    end
    theirs = User.create!(passkey_handle: "someone-else").accounts.create!(kind: "unseen", name: "Theirs")
    get unseen_account_url(theirs)
    assert_response :not_found
  end
end
