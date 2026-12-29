require "test_helper"

class CategoriesTest < ActionDispatch::IntegrationTest
  include LedgerHelpers

  setup { sign_in_as_owner }

  test "adding, renaming and removing one" do
    post categories_url, params: {category: {name: "Yarn", kind: "spending", emoji: "🧶"}}
    assert_redirected_to categories_url
    yarn = owner.accounts.categories.find_by!(name: "Yarn")
    patch category_url(yarn), params: {category: {name: "Wool", kind: "income", emoji: "🐑"}}
    assert_redirected_to category_url(yarn)
    assert_equal ["Wool", "spending", "🐑"], yarn.reload.values_at(:name, :kind, :emoji)
    delete category_url(yarn)
    assert_redirected_to categories_url
    assert_not Account.exists?(yarn.id)
  end

  test "problems are shown next to what was typed" do
    post categories_url, params: {category: {name: "Fun", kind: "spending"}}
    assert_response :unprocessable_content
    assert_select "#category_name-error", /already used by another category/
    patch category_url(owner.accounts.categories.find_by!(name: "Health")), params: {category: {name: ""}}
    assert_response :unprocessable_content
    assert_select "h1", "Change Health"
  end

  test "accounts and the ledger's own can't be reached or made" do
    [add_account, owner.ledger_account("exchange")].each do |account|
      get category_url(account)
      assert_response :not_found
      delete category_url(account)
      assert_response :not_found
    end
    %w[exchange current].each do |kind|
      post categories_url, params: {category: {name: "Sneaky", kind:}}
      assert_response :unprocessable_content
    end
  end

  test "uncategorised money has a page, but can't be changed or removed" do
    uncategorised = owner.ledger_account("spending")
    tea = add_movement("spending", "5", account: add_account, description: "Tea")
    get category_url(uncategorised)
    assert_select "h1", /Uncategorised/
    assert_select "a[href='#{edit_movement_path(tea)}']"
    assert_select "a[href='#{edit_category_path(uncategorised)}']", false

    get edit_category_url(uncategorised)
    assert_response :not_found
    delete category_url(uncategorised)
    assert_response :not_found
  end

  test "pages work when every category has been removed" do
    account = add_account
    owner.accounts.categories.each(&:remove_category)

    [categories_url, new_movement_url(account:), movements_url].each do |url|
      get url
      assert_response :success
    end
  end
end
