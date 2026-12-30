require "application_system_test_case"

class HomeTest < ApplicationSystemTestCase
  setup { sign_in_browser }

  test "the page works under the content security policy" do
    visit root_url

    assert_text "I look after your pennies"
    assert_equal "function", evaluate_script("typeof Turbo.visit")
    assert_equal "none", evaluate_script("getComputedStyle(document.querySelector('.klods-toc')).listStyleType")

    problems = page.driver.browser.logs.get(:browser).map(&:message)
    assert_empty problems
    assert page.evaluate_async_script("document.fonts.load('16px Nunito').then((fonts) => arguments[0](fonts.length > 0))")
  end

  test "the menu button opens the sidebar on a phone" do
    on_a_phone do
      visit root_url

      assert_no_selector "aside.klods-sidebar"
      within(".bottom-menu") { click_on "Accounts" }
      assert_selector "h1", text: "Accounts"
      assert_selector ".bottom-menu [aria-current=page]", text: "Accounts"
      click_on "More pages"
      assert_selector "aside.klods-sidebar", text: "Behind the scenes"
      within("aside") { click_on "Rules" }
      assert_selector "h1", text: "Rules"
      assert_no_selector "aside.klods-sidebar"
    end
  end
end
