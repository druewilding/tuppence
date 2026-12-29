require "test_helper"

class SecurityTest < ActionDispatch::IntegrationTest
  setup do
    claim(fake_device)
    @first = Passkey.first
  end

  test "a second passkey can be added, renamed and removed" do
    second = add_passkey("Phone")
    assert_equal ["Phone", 2], [second.name, Passkey.count]

    patch passkey_path(second), params: {passkey: {name: "  Old phone "}}
    assert_equal "Old phone", second.reload.name
    patch passkey_path(second), params: {passkey: {name: ""}}
    assert_response :unprocessable_content

    delete passkey_path(second)
    assert_equal [@first], Passkey.all.to_a
  end

  test "a passkey needs a name" do
    credential = answer_with_new_passkey(fake_device, options_passkeys_path, params: {passkey: {name: "Phone"}})
    post passkeys_path, params: {passkey: {name: " "}, credential:}

    assert_response :unprocessable_content
    assert_equal 1, Passkey.count
  end

  test "a bad name is refused before the device makes a passkey" do
    [nil, "", "  ", "x" * 61].each do |name|
      post options_passkeys_path, params: {passkey: {name:}}, as: :json

      assert_response :unprocessable_content
      assert_match(/\AName /, response.parsed_body["error"])
      assert_nil response.parsed_body["challenge"]
    end
  end

  test "the browser is told which passkeys there are, so a device isn't added twice" do
    post options_passkeys_path, params: {passkey: {name: "Phone"}}, as: :json
    assert_equal [@first.credential_id], response.parsed_body["excludeCredentials"].pluck("id")
  end

  test "the last passkey can't be removed" do
    delete passkey_path(@first)

    assert_equal [@first], Passkey.all.to_a
    follow_redirect!
    assert_select "[role=alert]", text: /only passkey/
  end

  test "removing a passkey signs out what used it, but not this browser" do
    add_passkey("Phone")
    here = Session.last
    elsewhere = Session.start(user: owner, device: "Lost laptop", passkey: @first)
    delete passkey_path(@first)

    assert_equal [here], Session.all.to_a
    assert_nil Session.find_by_token(elsewhere.token)
    get security_url
    assert_response :success
  end

  test "other browsers can be signed out, one at a time or all at once" do
    here = Session.last
    others = Array.new(3) { start_session }
    get security_url
    assert_select "#sessions"
    assert_select "strong", text: "Test browser", count: 3

    delete session_path(others.first)
    assert_not Session.exists?(others.first.id)
    delete others_sessions_path
    assert_equal [here], Session.all.to_a

    delete session_path(here)
    assert_redirected_to sign_in_url
    assert_equal 0, Session.count
  end

  private

  def add_passkey(name)
    credential = answer_with_new_passkey(fake_device, options_passkeys_path, params: {passkey: {name: "Phone"}})
    post passkeys_path, params: {passkey: {name:}, credential:}
    assert_redirected_to security_url
    Passkey.last
  end
end
