require "application_system_test_case"

class SettingsPageTest < ApplicationSystemTestCase
  test "switches save themselves, and ask before disconnecting an app" do
    make_token
    sign_in_browser
    visit root_url
    within("aside") { click_on "Settings" }
    assert_selector "h1", text: "Settings"

    dismiss_confirm { find("#ai_features").click }
    assert_selector "#ai_features[aria-checked=true]"
    assert_equal 1, ConnectedApp.count

    accept_confirm { find("#ai_features").click }
    assert_text "AI features are off now."
    assert_selector "#ai_features[aria-checked=false]"
    within("aside") { assert_no_text "AI apps" }
    assert_equal 0, ConnectedApp.count

    # Without anything to disconnect, there's nothing to ask, and the keyboard stays where it was.
    find("#number_labels").send_keys(:space)
    assert_text "Number labels are off now."
    assert_equal "number_labels", page.evaluate_script("document.activeElement.id")
    find("#ai_features").click
    within("aside") { assert_text "AI apps" }

    # One that connects while the page is open gets asked about too, before anything changes.
    assert_selector "#ai_features[aria-checked=true]"
    make_token
    find("#ai_features").click
    assert_text "AI features are still on, as Claude connected since you opened this page."
    dismiss_confirm { find("#ai_features").click }
    assert_equal 1, ConnectedApp.count
    accept_confirm { find("#ai_features").click }
    assert_text "AI features are off now."
    assert_equal 0, ConnectedApp.count
    on_a_phone { assert_no_sideways_scrolling }
    assert_no_browser_problems
  end
end
