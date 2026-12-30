require "application_system_test_case"

class SearchSystemTest < ApplicationSystemTestCase
  include LedgerHelpers

  setup do
    account = add_account
    add_movement("spending", "249.95", account:, description: "Mystery", date: 5.months.ago.to_date)
    2.times { add_movement("spending", "10", account:, description: "Corner Shop") }
    sign_in_browser
  end

  test "finding a payment, changing it and starting again" do
    visit movements_url
    assert_no_text "Mystery"
    fill_in "Find a name or an amount", with: "249"
    assert_selector "strong", text: "Mystery"
    assert_no_text "Where it went"

    click_on "Mystery"
    within("dialog") do
      fill_in "What was it?", with: "Boots"
      click_on "Save"
    end
    assert_text "Saved Boots."
    assert_selector "#money-found strong", text: "Boots"
    assert_field "Find a name or an amount", with: "249"
    assert_no_text "Where it went"

    fill_in "Find a name or an amount", with: ""
    assert_text "Where it went"
    fill_in "Find a name or an amount", with: "corner"
    within("#money-found") { click_on "See every payment" }
    assert_selector "h1", text: "Corner Shop"
    page.go_back
    assert_selector "#money-found strong", text: "Corner Shop", count: 3

    within("aside") { click_on "Money" }
    assert_text "Where it went"
    assert_field "Find a name or an amount", with: ""
    assert_no_browser_problems
  end
end
