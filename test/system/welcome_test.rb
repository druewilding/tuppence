require "application_system_test_case"

class WelcomeSystemTest < ApplicationSystemTestCase
  setup { owner }

  test "a visitor finds the instructions, and copies a command" do
    visit root_url
    click_on "Get your own Tuppence"
    # It glides there, and stops with all of it in sight, below the header.
    Selenium::WebDriver::Wait.new(timeout: 5).until do
      page.evaluate_script("document.querySelector('#get-yours').getBoundingClientRect().top >= 40 && document.querySelector('.get-yours').getBoundingClientRect().bottom <= innerHeight")
    end
    # Both parts start closed, so that they don't overwhelm anyone.
    assert_no_selector ".get-yours pre"
    find("summary", text: "Then put me online").click
    assert_selector ".get-yours__online pre", text: "bin/kamal setup-code"
    find("summary", text: "Try me on your computer first").click
    within(".get-yours__try") { first("button").click }
    assert_text(/Copied|Selected, now copy it/)
    assert_no_browser_problems
  end

  test "it fits on a phone, with pictures of a phone, and signing in is in sight" do
    on_a_phone do
      visit root_url
      assert_no_sideways_scrolling
      assert_match "home-phone", page.evaluate_script("document.querySelector('.shot--computer img').currentSrc")
      all(".get-yours summary").each(&:click)
      assert_selector ".get-yours pre", text: "docker build"
      assert_no_sideways_scrolling
      page.scroll_to(:bottom)
      within("header") { click_on "Sign in" }
      assert_selector "h1", text: "Is that you?"
    end
    assert_no_browser_problems
  end
end
