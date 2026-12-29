# Ways for tests to be the owner, or a stranger with a passkey.
module SignInHelpers
  def owner
    User.first || User.create!(passkey_handle: WebAuthn.generate_user_handle)
  end

  def start_session = Session.start(user: owner, device: "Test browser")

  def sign_in_cookie = Rails.configuration.x.sign_in_cookie.to_s

  # For integration tests. Skips the passkey.
  def sign_in_as_owner
    session = start_session
    # Sent as a header, as these tests keep cookies apart by host.
    host = integration_session.host
    integration_session.cookies.merge("#{sign_in_cookie}=#{session.token}; path=/", URI("http://#{host}/"))
    session
  end

  # A pretend browser and device, which signs properly.
  def fake_device(origin = "http://localhost")
    WebAuthn::FakeClient.new(origin, encoding: :base64url)
  end

  # Fetches the options from a page and answers them with a new passkey.
  def answer_with_new_passkey(device, options_path, params: {}, user_verified: true)
    post options_path, params: params, as: :json
    device.create(challenge: response.parsed_body["challenge"], user_verified:).to_json
  end

  def answer_with_passkey(device, user_verified: true, user_handle: owner.passkey_handle, **)
    post sign_in_options_path, as: :json
    device.get(
      challenge: response.parsed_body["challenge"],
      user_verified:,
      user_handle: user_handle && Base64.urlsafe_decode64(user_handle),
      **
    ).to_json
  end

  # Claims Tuppence through its setup page, leaving this test signed in with the device's passkey.
  def claim(device)
    code = OneTimeCode.issue_on_server(:setup)
    credential = answer_with_new_passkey(device, options_setup_path, params: {code:})
    post setup_path, params: {code:, credential:}
  end
end
