require "application_system_test_case"

class ToSortSystemTest < ApplicationSystemTestCase
  include LedgerHelpers

  setup { sign_in_browser }

  test "sorting payments one after another" do
    account = add_account
    add_movement("spending", "45", account:, description: "Harbour Café", date: 3.months.ago.to_date)
    add_movement("income", "90", account:, description: "Imaginary Zoo")
    visit root_url
    within("aside") { click_on "To sort 2" }

    # The browser asks for a category first, whether or not the menu has groups.
    assert_selector ".sort-form:invalid", count: 2
    find_field("Category for Imaginary Zoo").find("optgroup[label=Refunds] option", text: "Fun").select_option
    assert_selector ".sort-form:invalid", count: 1
    click_on "Save Imaginary Zoo"
    assert_text "Put Imaginary Zoo in Fun as a refund."
    assert_no_field "Category for Imaginary Zoo"
    within("aside") { assert_text(/To sort\s+1/) }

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

  test "sorting the last page while payments come and go" do
    account = add_account
    most = ToSortController::MOST
    snacks = Array.new(most + 3) { |index| add_movement("spending", "1", account:, description: "Snack #{index}.") }
    visit to_sort_index_url(page: 2)
    assert_text "Page 2 of 2"
    assert_no_link "See the rest"

    # Something else sorts two from the first page, so sorting one here leaves exactly a page.
    snacks.last(2).each { |snack| assert snack.destroy }
    sort_snack 0
    assert_field "Category for Snack 1."
    assert_field "Category for Snack 2."
    assert_no_link "See the rest"

    # A new one arrives, so there's more than a page when this one is finished.
    add_movement("spending", "1", account:, description: "Late snack")
    sort_snack 1
    sort_snack 2
    assert_no_text "Page 2 of 2"
    click_on "See the rest"
    assert_text "Late snack"
    assert_no_link "See the rest"
    assert_no_browser_problems
  end

  private

  def sort_snack(number)
    select "🍽️ Eating out", from: "Category for Snack #{number}."
    click_on "Save Snack #{number}."
    assert_no_field "Category for Snack #{number}."
  end
end
