require "application_system_test_case"

class WelcomeSystemTest < ApplicationSystemTestCase
  test "a visitor finds the instructions, and copies a command" do
    owner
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

  test "every link to sign in opens it on top of the page, and it leads home" do
    owner
    add_device.user_verified = false
    visit root_url
    ["header", ".welcome-hero", "footer"].each do |place|
      within(place) { click_on "Sign in" }
      assert_selector "dialog h2", text: "Do I know you?"
      click_on "Close"
      assert_no_selector "dialog"
    end

    within("footer") { click_on "Sign in" }
    within("dialog") do
      click_on "Sign in with your passkey"
      # A passkey that doesn't work says so here, and the front page stays.
      assert_text "Have another go."
    end
    assert_current_path root_path
    assert_no_browser_problems
  end

  test "signing in from the bottom of the page shows the top of the owner's own" do
    device = add_device
    visit setup_url
    fill_in "Setup code", with: OneTimeCode.issue_on_server(:setup)
    click_on "Make my passkey"
    assert_text "I'm all yours!"
    click_on "Sign out", match: :first
    assert_text "You're signed out."
    click_on "Dismiss"
    assert_no_selector ".klods-toast"

    page.scroll_to(:bottom)
    within("footer") { click_on "Sign in" }
    within("dialog") { click_on "Sign in with your passkey" }
    assert_selector "h1#hello"
    assert_no_selector "dialog"
    assert_equal 0, page.evaluate_script("scrollY")
    assert device.credentials.one?
    assert_no_browser_problems
  end

  test "it fits on a phone, with pictures of a phone, and signing in is in sight" do
    owner
    on_a_phone do
      visit root_url
      assert_no_sideways_scrolling
      assert_match "home-phone", page.evaluate_script("document.querySelector('.shot--computer img').currentSrc")
      all(".get-yours summary").each(&:click)
      assert_selector ".get-yours pre", text: "docker build"
      assert_no_sideways_scrolling
      page.scroll_to(:bottom)
      within("header") { click_on "Sign in" }
      assert_selector "dialog h2", text: "Do I know you?"
      assert_no_sideways_scrolling
      visit sign_in_url
      assert_selector "h1", text: "Do I know you?"
      assert_no_sideways_scrolling
    end
    assert_no_browser_problems
  end
end
