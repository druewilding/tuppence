require "application_system_test_case"

class TrendsSystemTest < ApplicationSystemTestCase
  include LedgerHelpers

  test "pointing at a day says what was spent by then, and a month leads to its payments" do
    account = add_account(opened_on: 1.year.ago.to_date)
    (0..6).each { |back| add_movement("spending", "100", account:, description: "Example Shop", date: Date.current.beginning_of_month << back) }
    sign_in_browser
    visit root_url
    within("aside") { click_on "Trends" }
    assert_selector "h1", text: "Trends"
    find(".sparkline-days").hover
    assert_selector ".sparkline-days__note", text: /#{Date.current.year}: .*usually 100kr/
    assert_no_browser_problems

    find(".columns--pairs li:nth-last-child(2) a").click
    assert_selector "h1", text: "Money"
    assert_text "Example Shop"
  end
end
