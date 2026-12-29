require "application_system_test_case"

class UnseenAccountsSystemTest < ApplicationSystemTestCase
  include LedgerHelpers

  setup { sign_in_browser }

  test "saying whose account some payments are from" do
    account = add_account
    2.times { add_movement("income", "500", account:, description: "From Zelda") }
    visit root_url
    within("aside") { click_on "Transfers" }
    click_on "Add an account I can't see"
    fill_in "Name", with: "Zelda"
    click_on "Add account"
    assert_text "Added Zelda."

    click_on "Make a rule for From Zelda"
    assert_select "Put it in", selected: "↔️ Zelda"
    click_on "See what fits"
    assert_text "It would sort 2 payments"
    click_on "Add rule"
    assert_text "It's sorted 2 payments."
    assert_text "1,000.00 DKK"
    assert_text "How I recognise it"

    click_on "Change this account"
    accept_confirm { click_on "Remove this account" }
    assert_text "Removed Zelda."
    assert_no_browser_problems
    assert_ledger_balances
  end
end
