require "application_system_test_case"

class ToSortSystemTest < ApplicationSystemTestCase
  include LedgerHelpers

  setup { sign_in_browser }

  test "sorting payments one after another" do
    account = add_account
    add_movement("spending", "45", account:, description: "Harbour Café", date: 3.months.ago.to_date)
    add_movement("income", "90", account:, description: "Imaginary Zoo")
    visit root_url
    within("aside") { click_on "To sort (2)" }

    find_field("Category for Imaginary Zoo").find("optgroup[label=Refunds] option", text: "Fun").select_option
    click_on "Save Imaginary Zoo"
    assert_text "Put Imaginary Zoo in Fun as a refund."
    assert_no_field "Category for Imaginary Zoo"
    within("aside") { assert_text "To sort (1)" }

    select "🍽️ Eating out", from: "Category for Harbour Café"
    click_on "Save Harbour Café"
    assert_text "Nothing left to sort!"
    click_on "Change it"
    assert_select "Category", selected: "🍽️ Eating out"
    assert_no_browser_problems
    assert_ledger_balances
  end

  test "deciding on a rule after all" do
    add_movement("spending", "45", account: add_account, description: "Imaginary Trains")
    visit to_sort_index_url
    click_on "Make a rule for Imaginary Trains"
    assert_field "When the bank says", with: "Imaginary Trains"
    assert_no_browser_problems
  end
end
