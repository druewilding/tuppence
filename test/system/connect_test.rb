require "application_system_test_case"

class ConnectTest < ApplicationSystemTestCase
  setup { sign_in_browser }

  test "the address can be copied" do
    visit root_url
    within("aside") { click_on "Connect an AI app" }
    assert_selector "h1", text: "Connect an AI app"

    page.driver.browser.add_permission("clipboard-write", "granted")
    page.driver.browser.add_permission("clipboard-read", "granted")
    click_on "Copy address"

    assert_button "Copied"
    assert_equal find("pre", match: :first).text, evaluate_async_script("navigator.clipboard.readText().then(arguments[0])")
    assert_button "Copy address"
    assert_empty page.driver.browser.logs.get(:browser).map(&:message)
  end
end
