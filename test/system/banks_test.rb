require "application_system_test_case"

class BanksSystemTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  include BankHelpers

  setup { sign_in_browser }

  test "bringing in an account from the pretend bank" do
    bring_in_account

    # The page shows the result by itself.
    perform_enqueued_jobs
    assert_text "The balance matches the bank's."
    # Paid on the first, so it's there from the first day of any month.
    assert_text "Pretend Landlord"

    click_on "Fetch now"
    assert_text "Fetching payments."
    perform_enqueued_jobs
    assert_text "Nothing new that time."
    assert_no_browser_problems
  end

  test "giving a payment a name of its own, and taking it away again" do
    bring_in_account
    perform_enqueued_jobs
    assert_text "The balance matches the bank's."
    on_a_phone do
      click_on "Pretend Landlord", match: :first
      within("dialog") do
        assert_text "Change Pretend Landlord"
        assert_text "Your bank calls it Pretend Landlord. Leave this empty if that's enough."
        fill_in "Your own name for it", with: "Home sweet home"
        click_on "Save"
      end
      assert_text "Saved Pretend Landlord (Home sweet home)."
      assert_selector "main li strong", text: "Pretend Landlord (Home sweet home)"
      assert_no_sideways_scrolling

      # The message can be on top of the payment on a small phone.
      click_on "Dismiss"
      click_on "Pretend Landlord (Home sweet home)"
      within("dialog") do
        assert_field "Your own name for it", with: "Home sweet home"
        fill_in "Your own name for it", with: ""
        click_on "Save"
      end
      assert_no_selector "main li strong", text: "Home sweet home"
      assert_selector "main li strong", text: "Pretend Landlord"
    end
    assert_no_browser_problems
  end

  test "fetching from every bank keeps the owner's place" do
    bring_in_account
    perform_enqueued_jobs
    assert_text "The balance matches the bank's."
    visit root_url
    assert_text "Your accounts"
    on_a_phone do
      click_on "Fetch from all my banks"
      assert_text "Fetching payments for 1 account…"
      page.execute_script("window.scrollTo(0, 300)")
      page.execute_script("window.stillHere = document.querySelector('[data-controller=refresh]')")
      # Long enough for the page to show itself again more than once.
      sleep 4.5
      assert page.evaluate_script("window.stillHere.isConnected")
      assert_equal 300, page.evaluate_script("Math.round(window.scrollY)")
      assert_no_sideways_scrolling
      perform_enqueued_jobs
      assert_text "Nothing new that time."
      assert_button "Fetch from all my banks"
      assert_equal 300, page.evaluate_script("Math.round(window.scrollY)")
    end
    assert_no_browser_problems
  end

  test "the menu and a new payment stay open while every bank is fetched" do
    bring_in_account
    perform_enqueued_jobs
    assert_text "The balance matches the bank's."
    visit root_url
    on_a_phone do
      click_on "Fetch from all my banks"
      assert_text "Fetching payments for 1 account…"
      click_on "More"
      assert_selector ".klods-page[data-sidebar-open]"
      sleep 2.5
      assert_selector ".klods-page[data-sidebar-open]"
      page.driver.browser.action.send_keys(:escape).perform
      assert_no_selector ".klods-page[data-sidebar-open]"
    end

    # The dialog is asked for while the page is on its way.
    page.driver.browser.network_conditions = {offline: false, latency: 800, throughput: 10_000_000}
    page.execute_script(<<~JS)
      document.addEventListener("turbo:before-fetch-request", ({ target }) => {
        if (target === document.documentElement) window.asked = true
      })
    JS
    Timeout.timeout(5) { sleep 0.05 until page.evaluate_script("window.asked === true") }
    click_on "Expect a payment"
    within("dialog") { fill_in "Where, or what for?", with: "Example Café" }
    sleep 2.5
    within("dialog") { assert_field "Where, or what for?", with: "Example Café" }
    assert_no_selector ".turbo-progress-bar"

    page.driver.browser.delete_network_conditions
    perform_enqueued_jobs
    within("dialog") { click_on "Cancel" }
    assert_text "Nothing new that time."
    assert_no_browser_problems
  end

  test "a payment that's being typed isn't lost while the bank is fetched" do
    bring_in_account
    click_on "Add money out"
    fill_in "What was it?", with: "Example Café"
    perform_enqueued_jobs
    # Longer than the page waits before it shows itself again.
    sleep 2.5
    assert_field "What was it?", with: "Example Café"

    # It carries on once the dialog is closed.
    within("dialog") { click_on "Cancel" }
    assert_no_text "Fetching payments."
    assert_text "The balance matches the bank's."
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

  private

  def bring_in_account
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
  end
end
