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
      within(".klods-bottom-nav") { click_on "Accounts" }
      assert_selector "h1", text: "Accounts"
      assert_selector ".klods-bottom-nav [aria-current=page]", text: "Accounts"
      assert_no_selector ".klods-bottom-nav button[aria-current]"
      click_on "More pages"
      assert_selector "aside.klods-sidebar", text: "Security"
      within("aside") { click_on "Rules" }
      assert_selector "h1", text: "Rules"
      assert_no_selector "aside.klods-sidebar"
    end
  end

  test "the error pages have the same font" do
    %w[404 422 500 406-unsupported-browser].each do |name|
      visit "/#{name}.html"
      assert_match(/\ANunito/, page.evaluate_script("getComputedStyle(document.querySelector('h1')).fontFamily"))
      assert page.evaluate_async_script("document.fonts.load('16px Nunito').then((fonts) => arguments[0](fonts.length > 0), () => arguments[0](false))"), name
    end
    assert_no_browser_problems
  end
end
