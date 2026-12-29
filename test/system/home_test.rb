require "application_system_test_case"

class HomeTest < ApplicationSystemTestCase
  setup { sign_in_browser }

  test "the page works under the content security policy" do
    visit root_url

    assert_text "Hello, I'm Tuppence"
    assert_equal "function", evaluate_script("typeof Turbo.visit")
    assert_equal "none", evaluate_script("getComputedStyle(document.querySelector('.klods-toc')).listStyleType")

    problems = page.driver.browser.logs.get(:browser).map(&:message)
    assert_empty problems
  end

  test "the menu button opens the sidebar on a phone" do
    page.current_window.resize_to(400, 800)
    visit root_url

    assert_no_selector "aside.klods-sidebar"
    find("button.klods-sidebar-toggle").click
    assert_selector "aside.klods-sidebar", text: "What's coming"
  ensure
    page.current_window.resize_to(1400, 1400)
  end
end
