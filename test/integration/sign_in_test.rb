require "test_helper"

class SignInTest < ActionDispatch::IntegrationTest
  setup do
    @device = fake_device
    claim(@device)
    @handle = owner.passkey_handle
    delete sign_out_path
  end

  test "a passkey signs you in, to the page you asked for" do
    get connect_url
    assert_redirected_to sign_in_url
    post sign_in_path, params: {credential: answer_with_passkey(@device)}

    assert_redirected_to connect_url
    follow_redirect!
    assert_response :success
    assert_not_nil Passkey.first.last_used_at
  end

  test "an address too long to remember doesn't get in the way of signing in" do
    room = Authentication::LONGEST_RETURN_TO - connect_url(x: "").to_json.bytesize
    # The second takes up six times the room, as & is stored as \\u0026.
    ["#{connect_path}?x=#{"a" * room}", "#{connect_path}?x=#{"&" * (room / 6)}"].each do |longest|
      get longest
      assert_nil flash[:alert]
      post sign_in_path, params: {credential: answer_with_passkey(@device)}
      assert_redirected_to "http://localhost#{longest}"
      delete sign_out_path

      get security_path
      get "#{longest}#{"&" * 5000}"
      assert_redirected_to sign_in_url
      follow_redirect!
      assert_select "[role=alert]", /too long for me to remember/
      post sign_in_path, params: {credential: answer_with_passkey(@device)}
      assert_redirected_to root_url
      delete sign_out_path
    end
  end

  test "the cookie is out of reach of scripts and other sites" do
    post sign_in_path, params: {credential: answer_with_passkey(@device)}

    cookie = Array(response.headers["Set-Cookie"]).flat_map { it.split("\n") }.find { it.start_with?("#{sign_in_cookie}=") }
    assert_match(/httponly/i, cookie)
    assert_match(/samesite=lax/i, cookie)
    assert_no_match(/domain=/i, cookie)
  end

  test "the same answer can't be sent twice, even with the old cookies" do
    credential = answer_with_passkey(@device)
    before = integration_session.cookies.to_hash.dup
    post sign_in_path, params: {credential:}
    assert_response :redirect

    reset!
    host! "localhost"
    before.each { |name, value| integration_session.cookies[name] = value }
    assert_refused credential
  end

  test "an answer that's too late is refused" do
    credential = answer_with_passkey(@device)
    travel 6.minutes
    assert_refused credential
  end

  test "a passkey used without a fingerprint, face or PIN is refused" do
    assert_refused answer_with_passkey(@device, user_verified: false)
  end

  test "a passkey for another site is refused" do
    imposter = WebAuthn::FakeClient.new("https://tuppence.example.net", encoding: :base64url, authenticator: @device.send(:authenticator))
    assert_refused answer_with_passkey(imposter, rp_id: "localhost")
  end

  test "a passkey I don't know is refused" do
    stranger = fake_device
    stranger.create(user_verified: true)
    assert_refused answer_with_passkey(stranger)
  end

  test "a passkey belonging to someone else is refused" do
    assert_refused answer_with_passkey(@device, user_handle: WebAuthn.generate_user_handle)
    assert_refused answer_with_passkey(@device, user_handle: nil)
  end

  test "nonsense is refused" do
    [nil, "", "nonsense", "[]", "{}", '{"type":"public-key","id":"x","rawId":"x","response":{}}'].each do |credential|
      post sign_in_options_path, as: :json
      assert_refused credential
    end
  end

  test "a removed passkey no longer works" do
    credential = answer_with_passkey(@device)
    Passkey.first.destroy!
    assert_refused credential
  end

  test "signing out ends the session, not only the cookie" do
    session = sign_in_as_owner
    delete sign_out_path

    assert_redirected_to root_url
    assert_nil Session.find_by_token(session.token)
  end

  test "too many tries are stopped, with a message" do
    20.times { post sign_in_path, params: {credential: "nonsense"} }
    assert_response :unprocessable_content
    post sign_in_path, params: {credential: "nonsense"}
    assert_told_to_wait
    post sign_in_options_path, as: :json
    assert_response :too_many_requests
    assert_match(/Wait a few minutes/, response.parsed_body["error"])

    21.times { post recover_path, params: {code: "wrong"} }
    assert_told_to_wait
  end

  test "codes and passkeys stay out of the log" do
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    Rails.logger.broadcast_to(logger)
    credential = answer_with_passkey(@device)
    post sign_in_path, params: {credential:}
    post recover_path, params: {code: "WXYZ-WXYZ-WXYZ-WXYZ"}

    assert_includes log.string, "[FILTERED]"
    assert_not_includes log.string, "WXYZ"
    assert_not_includes log.string, JSON.parse(credential)["response"]["signature"]
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end

  test "it opens on top of the front page, but never on top of the owner's money" do
    owner
    get sign_in_url, headers: {"Turbo-Frame" => "sign-in"}
    assert_select "turbo-frame#sign-in h2", "Do I know you?"
    # Signing in or getting back in is about the whole page, not only what's in the dialog.
    assert_select "form[data-turbo-frame=_top] input[type=submit][value='Sign in with your passkey']"
    assert_select "a[href='#{recover_path}'][data-turbo-frame=_top]", "Help me get back in"

    get sign_in_url, headers: {"Turbo-Frame" => "modal"}
    assert_select "turbo-frame", 0
    assert_select "h1", "Do I know you?"
  end

  private

  # Turbo ignores a refusal that isn't a page.
  def assert_told_to_wait
    assert_response :too_many_requests
    assert_equal "text/html", response.media_type
    assert_select "[role=alert]", text: /Wait a few minutes/
    assert_select "form input[type=submit]"
  end

  def assert_refused(credential)
    post sign_in_path, params: {credential:}
    assert_response :unprocessable_content
    # Not the front page, as that's there for strangers too.
    get security_url
    assert_redirected_to sign_in_url
  end
end
