require "application_system_test_case"

class ConnectTest < ApplicationSystemTestCase
  setup { sign_in_browser }

  test "the address can be copied" do
    visit root_url
    within("aside") { click_on "AI apps" }
    assert_selector "h1", text: "AI apps"

    page.driver.browser.add_permission("clipboard-write", "granted")
    page.driver.browser.add_permission("clipboard-read", "granted")
    click_on "Copy address"

    assert_button "Copied"
    assert_equal find("pre", match: :first).text, evaluate_async_script("navigator.clipboard.readText().then(arguments[0])")
    assert_button "Copy address"
    assert_empty page.driver.browser.logs.get(:browser).map(&:message)
  end

  test "the box for their own style shows once it's chosen" do
    visit connect_path
    assert_no_field "Your own style"
    choose "My own", allow_label_click: true
    fill_in "Your own style", with: "Talk like a pirate"
    within(".ai-style") { click_on "Save" }

    assert_text "Your apps hear about it with my next answer"
    assert_field "Your own style", with: "Talk like a pirate"
    choose "Gentle", allow_label_click: true
    assert_no_field "Your own style"
    on_a_phone do
      visit connect_path
      assert_equal 360, page.evaluate_script("document.documentElement.scrollWidth")
      choose "My own", allow_label_click: true
    end
  end
end
