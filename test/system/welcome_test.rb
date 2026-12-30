require "application_system_test_case"

class WelcomeSystemTest < ApplicationSystemTestCase
  setup { owner }

  test "a visitor finds the instructions, and copies a command" do
    visit root_url
    click_on "Get your own Tuppence"
    # It glides there, and stops just below the header.
    Selenium::WebDriver::Wait.new(timeout: 5).until { page.evaluate_script("document.querySelector('#get-yours').getBoundingClientRect().top").between?(40, 120) }
    within(".get-yours__try") { first("button").click }
    assert_text(/Copied|Selected, now copy it/)
    assert_no_browser_problems
  end

  test "it fits on a phone, with pictures of a phone, and signing in is in sight" do
    on_a_phone do
      visit root_url
      assert_no_sideways_scrolling
      assert_match "home-phone", page.evaluate_script("document.querySelector('.shot--computer img').currentSrc")
      page.scroll_to(:bottom)
      within("header") { click_on "Sign in" }
      assert_selector "h1", text: "Is that you?"
    end
    assert_no_browser_problems
  end
end
