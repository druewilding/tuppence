require "application_system_test_case"

class MonzoSystemTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  include BankHelpers
  include MonzoHelpers

  setup { sign_in_browser }

  test "the second step, and bringing in an account and a pot" do
    with_monzo do |monzo|
      monzo.pots = [{id: "pot_1", name: "Rainy day", balance: 37, currency: "GBP", deleted: false}]
      monzo.payments = [monzo_payment(-3_63, "Example Café"), pot_payment(-37)]
      monzo.balance = 96_00
      # The first step is at Monzo.
      connection = BankConnection.start(user: owner, bank_name: "Monzo", country: "GB")
      connection.sign_in("code")

      visit confirm_bank_connection_url(connection)
      assert_fits_a_phone
      monzo.approved_at = Time.current
      click_on "I've approved it"
      assert_text "Connected to Monzo."
      assert_fits_a_phone
      ["Monzo, ending 1234", "Rainy day"].each do |name|
        visit bank_connection_url(connection)
        click_on "Bring in #{name}"
        assert_selector "h1", text: "Bring in #{name}"
        assert_selector "html:not([aria-busy])"
        click_on "Bring it in"
        assert_text "Fetching payments."
        perform_enqueued_jobs
        assert_text "The balance matches the bank's."
      end

      visit transfers_url
      assert_text "Rainy day"
      assert_fits_a_phone
      assert_no_browser_problems
    end
  end

  private

  def assert_fits_a_phone
    on_a_phone do
      assert_equal 360, page.evaluate_script("document.documentElement.scrollWidth")
    end
  end
end
