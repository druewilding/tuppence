require "application_system_test_case"

class PasskeysTest < ApplicationSystemTestCase
  setup { visit root_url }

  test "the offline page is ready straight after signing in" do
    # It may be left over from another test.
    evaluate_async_script("navigator.serviceWorker.getRegistrations().then((all) => Promise.all(all.map((one) => one.unregister()))).then(arguments[0])")
    add_device
    fill_in "Setup code", with: OneTimeCode.issue_on_server(:setup)
    click_on "Make my passkey"
    assert_text "I'm all yours!"
    assert evaluate_async_script(<<~JS), "The service worker isn't there"
      const done = arguments[0]
      setTimeout(() => done(false), 4000)
      navigator.serviceWorker.ready.then(() => done(true))
    JS
  end

  test "claiming Tuppence, signing out, signing in and getting back in with a code" do
    add_device
    assert_text "Are you my owner?"

    fill_in "Setup code", with: "0000-0000-0000-0000"
    click_on "Make my passkey"
    assert_text "That setup code isn't right"
    assert_equal 0, User.count
    # Chrome reports the refusal, which is expected.
    page.driver.browser.logs.get(:browser)

    fill_in "Setup code", with: OneTimeCode.issue_on_server(:setup)
    click_on "Make my passkey"
    assert_text "I'm all yours!"

    click_on "Make recovery codes"
    assert_text "I can't show them again"
    code = find("pre").text.split.first
    click_on "I've saved them"
    assert_text "You have 8 codes left"
    go_back
    assert_text "You have 8 codes left"
    assert_no_text code

    visit security_url
    dismiss_confirm(/stop working straight away/) { click_on "Replace my recovery codes…" }
    assert_selector "h1", text: "Security"
    saved = OneTimeCode.saved.pluck(:id)
    assert_equal 8, saved.size
    accept_confirm { click_on "Replace my recovery codes…" }
    assert_text "I can't show them again"
    old_code, code = code, find("pre").text.split.first
    assert_empty OneTimeCode.saved.pluck(:id) & saved

    click_on "Sign out", match: :first
    assert_text "You're signed out."
    visit setup_url
    assert_current_path sign_in_path

    visit connect_url
    click_on "Sign in"
    assert_selector "h1", text: "AI apps"

    click_on "Sign out"
    assert_text "You're signed out."
    within("header") { click_on "Sign in" }
    within("dialog") { click_on "Help me get back in" }
    fill_in "Recovery code", with: old_code
    click_on "Get back in"
    assert_text "it has been used or replaced"
    # Chrome reports the refusal, which is expected.
    page.driver.browser.logs.get(:browser)
    fill_in "Recovery code", with: code
    click_on "Get back in"
    assert_text "You're back!"
    assert_text "You have 7 codes left"
    assert_no_browser_problems
  end

  test "adding a passkey from another device, and removing it" do
    sign_in_browser
    owner.passkeys.create!(name: "Laptop", credential_id: "bGFwdG9w", public_key: "unused")
    add_device
    visit security_url
    click_on "Add a passkey"
    click_on "Add passkey"
    assert evaluate_script("document.querySelector('#passkey_name').matches(':invalid')")
    fill_in "Name", with: "   "
    click_on "Add passkey"
    assert_text "Name can't be blank"
    assert_empty @device.credentials
    # Chrome reports the refusal, which is expected.
    page.driver.browser.logs.get(:browser)

    fill_in "Name", with: "Phone"
    click_on "Add passkey"
    assert_text "Added Phone."

    accept_confirm { click_on "Remove Phone" }
    assert_text "Removed Phone"
    assert_no_button "Remove Laptop"
    assert_no_browser_problems
  end

  test "someone who tries too many recovery codes is told to wait" do
    owner
    visit recover_url
    21.times do |try|
      fill_in "Recovery code", with: "wrong #{try}"
      click_on "Get back in"
      # The form comes back empty once the answer has arrived.
      assert_field "Recovery code", with: ""
    end

    assert_text "Wait a few minutes"
  end

  test "a device without the passkey can't sign in" do
    owner
    device = add_device
    device.user_verified = false
    visit sign_in_url
    click_on "Sign in"

    assert_text "Have another go."
    assert_button "Sign in"
  end
end
