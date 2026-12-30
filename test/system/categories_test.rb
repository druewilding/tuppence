require "application_system_test_case"

class CategoriesSystemTest < ApplicationSystemTestCase
  include LedgerHelpers

  setup { sign_in_browser }

  test "adding a category, using it and removing it" do
    add_account
    visit root_url
    within("aside") { click_on "Categories" }
    assert_text "Groceries"
    click_on "Add a category"
    fill_in "Name", with: "Yarn"
    page.execute_script("document.querySelector('#category_emoji').value = '🐑'")
    click_on "Add category"
    assert_text "Added Yarn."

    within("aside") { click_on "Money in and out" }
    # The Categories page has a link called "Money out" too.
    assert_selector "h1", text: "Money in and out"
    click_on "Money out"
    fill_in "How much?", with: "120"
    fill_in "What was it?", with: "Blue wool"
    select "Yarn", from: "Category"
    select "Everyday (DKK)", from: "From which account?"
    click_on "Add"
    assert_text "Added Blue wool."
    assert_text "Where it went"

    find("a", text: /\A🐑 Yarn/).click
    assert_selector "h1", text: "🐑 Yarn"
    assert_text "Blue wool"
    click_on "Change this category"
    accept_confirm { click_on "Remove this category" }
    assert_text "Removed Yarn."

    within("aside") { click_on "Money in and out" }
    assert_text "Uncategorised"
    assert_text "Blue wool"
    assert_no_browser_problems
    assert_ledger_balances
  end

  test "a refund comes off its category" do
    shopping = owner.accounts.categories.find_by!(name: "Shopping")
    add_movement("spending", "300", account: add_account, description: "Coat", category_id: shopping.id)
    visit movements_url
    click_on "Money in"
    fill_in "How much?", with: "120"
    fill_in "What was it?", with: "Money back"
    find_field("Category").find("optgroup[label=Refunds] option", text: "Shopping").select_option
    select "Everyday (DKK)", from: "Into which account?"
    click_on "Add"
    assert_text "Added Money back."
    assert_text "Refund · 🛍️ Shopping"
    assert_no_text "Where it came from"

    find("a", text: /\A🛍️ Shopping/).click
    assert_selector "h1", text: "Shopping"
    assert_text "180.00kr"
    click_on "Money back"
    assert_select "Category", selected: "🛍️ Shopping"
    assert_no_browser_problems
    assert_ledger_balances
  end
end
