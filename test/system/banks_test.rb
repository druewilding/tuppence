require "application_system_test_case"

class BanksSystemTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  include BankHelpers

  setup { sign_in_browser }

  test "bringing in an account from the pretend bank" do
    visit root_url
    click_on "Add an account"
    click_on "Connect a bank"
    select "Denmark", from: "Where's your bank?"
    click_on "Show banks"
    select "Pretend Bank", from: "Which one?"
    click_on "Go to my bank"
    assert_text "Connected to Pretend Bank."

    click_on "Bring in Everyday account, ending 1234"
    fill_in "Name", with: "Lunchtime"
    click_on "Bring it in"
    assert_text "Fetching payments."

    # The page shows the result by itself.
    perform_enqueued_jobs
    assert_text "The balance matches the bank's."
    assert_text "The Example Company"

    click_on "Fetch now"
    assert_text "Fetching payments."
    perform_enqueued_jobs
    assert_text "Nothing new that time."
    assert_no_browser_problems
  end

  test "a problem listing the banks is explained" do
    bank = ExampleBank.new
    bank.define_singleton_method(:banks) { |_country| raise BankSource::Error, "ASPSP_ERROR" }
    with_bank(bank) do
      visit new_bank_connection_url
      select "Denmark", from: "Where's your bank?"
      click_on "Show banks"

      assert_text "The bank had a problem."
      assert_select "Where's your bank?", selected: "Denmark"
      # Chrome mentions that it didn't work, and nothing else.
      assert_match(/422/, page.driver.browser.logs.get(:browser).map(&:message).sole)
    end
  end
end
