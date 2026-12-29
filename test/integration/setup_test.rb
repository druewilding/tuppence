require "test_helper"

class SetupTest < ActionDispatch::IntegrationTest
  test "a setup code and a passkey claim Tuppence" do
    claim(fake_device)

    assert_redirected_to security_url
    assert_equal 1, User.count
    assert_equal 1, Passkey.count
    assert_equal 0, OneTimeCode.count
    get root_url
    assert_response :success
  end

  test "the passkey must be kept on the device, behind a fingerprint, face or PIN" do
    post options_setup_path, params: {code: OneTimeCode.issue_on_server(:setup)}, as: :json

    options = response.parsed_body
    assert_equal "localhost", options["rp"]["id"]
    assert_equal({"resident_key" => "required", "user_verification" => "required"}, options["authenticatorSelection"].to_h.transform_keys(&:underscore).slice("resident_key", "user_verification"))
  end

  test "a wrong or missing code gets nowhere" do
    code = OneTimeCode.issue_on_server(:setup)
    [nil, "", "0000-0000-0000-0000"].each do |wrong|
      post options_setup_path, params: {code: wrong}, as: :json
      assert_response :unprocessable_content
      assert_nil response.parsed_body["challenge"]
    end

    # Even with a passkey that's been properly made.
    credential = answer_with_new_passkey(fake_device, options_setup_path, params: {code:})
    post setup_path, params: {code: "0000-0000-0000-0000", credential:}
    assert_response :unprocessable_content
    assert_equal 0, User.count
    assert OneTimeCode.valid_code?(:setup, code)
  end

  test "a passkey made without checking who's there is refused, and the code still works" do
    code = OneTimeCode.issue_on_server(:setup)
    credential = answer_with_new_passkey(fake_device, options_setup_path, params: {code:}, user_verified: false)
    post setup_path, params: {code:, credential:}

    assert_response :unprocessable_content
    assert_equal 0, User.count
    assert OneTimeCode.valid_code?(:setup, code)
  end

  test "too many tries are stopped, with a message" do
    20.times { post options_setup_path, params: {code: "wrong"}, as: :json }
    assert_response :unprocessable_content
    post options_setup_path, params: {code: "wrong"}, as: :json
    assert_response :too_many_requests
    post setup_path, params: {code: "wrong"}
    assert_response :too_many_requests
    assert_select "[role=alert]", text: /Wait a few minutes/
  end

  test "setup closes once there's an owner" do
    claim(fake_device)
    code = OneTimeCode.issue_on_server(:setup)
    reset!
    host! "localhost"

    get setup_url
    assert_redirected_to sign_in_url
    post options_setup_path, params: {code:}, as: :json
    assert_response :forbidden
    post setup_path, params: {code:, credential: "{}"}
    assert_redirected_to sign_in_url
    assert_equal 1, User.count
  end

  test "only one of two people setting up at once becomes the owner" do
    code = OneTimeCode.issue_on_server(:setup)
    credential = answer_with_new_passkey(fake_device, options_setup_path, params: {code:})
    first = owner
    # Past the check at the start, but not the one that counts.
    assert_raises(User::AlreadyClaimed) { User.claim!(code:, passkey_handle: "x", passkey: {}) }
    post setup_path, params: {code:, credential:}

    assert_redirected_to sign_in_url
    assert_equal [first], User.all.to_a
  end
end
