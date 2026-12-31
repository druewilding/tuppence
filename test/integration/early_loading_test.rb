require "test_helper"

# Turbo loads a page as soon as the pointer rests on its link.
class EarlyLoadingTest < ActionDispatch::IntegrationTest
  EARLY = {"X-Sec-Purpose" => "prefetch"}

  setup do
    ActionController::Base.allow_forgery_protection = true
    owner
  end
  teardown { ActionController::Base.allow_forgery_protection = false }

  test "a page that's loaded early doesn't touch the session, so what a save had to say isn't lost" do
    sign_in_as_owner
    get settings_url
    assert session_cookie_sent?

    patch settings_url, params: {user: {number_labels: false}, authenticity_token: css_select("meta[name=csrf-token]").first["content"]}
    assert_response :see_other
    said = flash[:notice]
    assert said.present?

    get rules_url, headers: EARLY
    assert_response :success
    assert_not session_cookie_sent?

    get settings_url
    assert_select ".klods-toast__body", said
  end

  test "being sent to sign in is remembered, even if it was early" do
    get rules_url, headers: EARLY
    assert_redirected_to sign_in_url
    assert_equal rules_url, session[:return_to]
    assert session_cookie_sent?
  end

  test "the first page keeps its token, even if it was early" do
    get sign_in_url, headers: EARLY
    assert_response :success
    assert session_cookie_sent?
  end

  private

  def session_cookie_sent? = Array(response.headers["set-cookie"]).join("\n").match?(/^#{Regexp.escape(Rails.application.config.session_options[:key])}=/)
end
