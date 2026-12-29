require "application_system_test_case"

class BanksSystemTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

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
end
