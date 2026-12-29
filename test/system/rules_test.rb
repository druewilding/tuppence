require "application_system_test_case"

class RulesSystemTest < ApplicationSystemTestCase
  include LedgerHelpers

  setup { sign_in_browser }

  test "making a rule from a name, seeing what fits, and removing it" do
    account = add_account
    2.times { add_movement("spending", "45", account:, description: "Imaginary Trains") }
    visit root_url
    within("aside") { click_on "Rules" }
    click_on "Make a rule for Imaginary Trains"
    assert_field "When the bank says", with: "Imaginary Trains"
    select "Transport", from: "Put it in"
    click_on "See what fits"
    assert_text "It would sort 2 payments"
    assert_text "Nothing has changed yet."
    click_on "Add rule"
    assert_text "Added your rule. It's sorted 2 payments."
    assert_no_text "Still to sort"

    find("a", text: "“Imaginary Trains”").click
    accept_confirm { click_on "Remove this rule" }
    assert_text "Removed your rule for “Imaginary Trains”."
    assert_text "Still to sort"
    assert_no_browser_problems
    assert_ledger_balances
  end

  test "making a rule for a type of shop" do
    account = add_account
    cafe = add_movement("spending", "45", account:, description: "Example Café")
    details = {"credit_debit_indicator" => "DBIT", "creditor" => {"name" => "Example Café"}, "merchant_category_code" => "5814"}
    account.bank_transactions.create!(date: cafe.date, minor_units: -45_00, details:, movement: cafe)
    visit rules_url
    click_on "Add a rule for a type of shop"
    select "Restaurants, cafés and bars", from: "Type of shop"
    select "Eating out", from: "Put it in"
    click_on "See what fits"
    assert_text "It would sort 1 payment"
    click_on "Add rule"
    assert_text "Added your rule. It's sorted 1 payment."
    assert_no_text "Types of shop without a category"
    assert_selector "a", text: "Restaurants, cafés and bars"
    assert_no_browser_problems
    assert_ledger_balances
  end

  test "undoing what an app added" do
    add_movement("spending", "45", account: add_account, description: "Imaginary Trains")
    rule = CategoryRule.new(words: "trains", category: owner.accounts.categories.find_by!(name: "Transport"))
    RuleChange.add([rule], user: owner, app_name: "Example App")
    visit rules_url
    assert_text "1 payment · added by Example App"
    find("summary", text: "See it").click
    assert_text "“trains” in 🚌 Transport"
    accept_confirm { click_on "Undo: Example App added 1 rule" }
    assert_text "Undone. I've taken away 1 rule."
    assert_text "Still to sort"
    assert_no_button "Undo: Example App added 1 rule"
    assert_no_browser_problems
  end
end
