require "application_system_test_case"

class FileImportsSystemTest < ApplicationSystemTestCase
  include LedgerHelpers
  include NatwestHelpers
  include ActiveJob::TestHelper

  setup { sign_in_browser }

  test "bringing in a file from NatWest" do
    Tempfile.create(["payments", ".csv"]) do |file|
      file.write(natwest_file([9.days.ago.to_date, "BAC", "EXAMPLE LTD , SALARY", "50.00"], [2.days.ago.to_date, "POS", "1234 01MAR26 , IMAGINARY TEA , LEEDS GB", "-3.50"]))
      file.flush
      visit new_account_url
      click_on "Choose a file"
      attach_file "CSV file", file.path
      click_on "Show me what's in it"
      # Before the file goes, as the browser may still be sending it.
      assert_text "2 payments, from"
    end
    assert_text "IMAGINARY TEA"

    fill_in "Name", with: "UK"
    click_on "Add it to Tuppence"
    assert_text "Adding 2 payments from your file."

    # The page shows the result by itself.
    perform_enqueued_jobs
    assert_text "I added 2 payments from the last file"
    assert_text "146.50 GBP"
    assert_text "The balance matches the bank's"
    assert_no_browser_problems
    assert_ledger_balances
  end
end
