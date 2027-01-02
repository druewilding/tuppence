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
    fill_in "Find a name, note or amount", with: "249"
    assert_selector "strong", text: "Mystery"
    assert_no_text "Where it went"

    click_on "Mystery"
    within("dialog") do
      fill_in "What was it?", with: "Boots"
      click_on "Save"
    end
    assert_text "Saved Boots."
    assert_selector "#money-found strong", text: "Boots"
    assert_field "Find a name, note or amount", with: "249"
    assert_no_text "Where it went"

    fill_in "Find a name, note or amount", with: ""
    assert_text "Where it went"
    fill_in "Find a name, note or amount", with: "corner"
    within("#money-found") { click_on "See every payment" }
    assert_selector "h1", text: "Corner Shop"
    page.go_back
    assert_selector "#money-found strong", text: "Corner Shop", count: 3

    within("aside") { click_on "Money" }
    assert_text "Where it went"
    assert_field "Find a name, note or amount", with: ""
    assert_no_browser_problems
  end

  test "leaving just after typing still gets there" do
    visit movements_url
    assert_field "Find a name, note or amount"
    # Slower than the pause before it looks.
    network(latency: 800)
    page.execute_script(<<~JS)
      const box = document.querySelector("#money-find input[type=search]")
      box.value = "corner"
      box.dispatchEvent(new Event("input", { bubbles: true }))
      document.querySelector("aside a[href='/shops']").click()
    JS
    assert_selector "h1", text: "Shops", wait: 5
  ensure
    network(latency: 0)
  end

  private

  def network(latency:)
    page.driver.browser.execute_cdp("Network.enable")
    page.driver.browser.execute_cdp("Network.emulateNetworkConditions", offline: false, latency:, downloadThroughput: -1, uploadThroughput: -1)
  end
end
