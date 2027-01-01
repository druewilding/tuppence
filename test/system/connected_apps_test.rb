require "application_system_test_case"
require "socket"

# Connects a pretend Claude Code, which listens on this computer for its answer, through a real browser. That's what
# shows whether the security policy and Turbo let the answer through.
class ConnectedAppsTest < ApplicationSystemTestCase
  setup do
    @listener = TCPServer.new("127.0.0.1", 0)
    @answers = Queue.new
    @app = Thread.new do
      loop do
        browser = @listener.accept
        path = browser.gets.to_s.split[1]
        # Sends the browser on to another address, as an app's site may.
        browser.write(path&.start_with?("/callback") ?
          "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:#{port}/done\r\nConnection: close\r\n\r\n" :
          "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nConnection: close\r\n\r\n<h1>Back at the app</h1>")
        browser.close
        @answers << path if path&.start_with?("/callback")
      end
    end
  end

  teardown do
    @app.kill
    @listener.close
  end

  test "signing in, letting an app in, and disconnecting it" do
    add_device
    visit setup_url
    fill_in "Setup code", with: OneTimeCode.issue_on_server(:setup)
    click_on "Make my passkey"
    assert_text "I'm all yours!"
    click_on "Sign out", match: :first
    assert_text "You're signed out."

    visit app_link
    click_on "Sign in"
    assert_selector "h1", text: "Can Claude Code talk to me?"
    assert_text "Back to an app on this computer, at localhost:#{port}"
    assert_no_browser_problems
    assert_text "Untick anything else you don't want Claude Code to be able to do."
    assert_field "See your payments", checked: true, disabled: true
    assert_field "Make a plan until payday", checked: true
    uncheck "Add, change and remove your rules", allow_label_click: true
    assert_field "See everyone's names", checked: false
    check "See everyone's names", allow_label_click: true
    on_a_phone { assert_no_sideways_scrolling }
    click_on "Allow"
    assert_text "Back at the app"
    answer = Rack::Utils.parse_query(URI.parse(@answers.pop(timeout: 5)).query)
    assert_equal ["app-state", "http://localhost:3000"], answer.values_at("state", "iss")
    assert answer["code"].present?

    # The app would swap the code for a token now.
    OauthAccessToken.create!(OauthAccessGrant.last.slice(:connected_app, :application, :resource_owner_id, :scopes, :resource).merge(expires_in: 60))
    visit root_url
    within("aside") { click_on "AI apps" }
    assert_text "Claude Code from claude.ai"
    assert_no_text "Can add and remove your rules"
    assert_text "Can make plans until payday"
    assert_text "Sees everyone's names"
    click_on "Hide people's names from Claude Code"
    assert_text "I'm hiding who you've paid or been paid by from Claude Code now, unless it looks like a business."
    accept_confirm { click_on "Show everyone's names to Claude Code" }
    assert_text "Claude Code can see everyone's names now."
    accept_confirm { click_on "Disconnect Claude Code" }
    assert_text "Disconnected Claude Code."
    assert_text "Nothing's connected yet."
    assert_equal 0, OauthAccessToken.count
  end

  test "saying no" do
    sign_in_browser
    visit app_link
    click_on "Don't allow"
    assert_text "Back at the app"
    assert_includes @answers.pop(timeout: 5), "error=access_denied"
  end

  private

  def port = @listener.addr[1]

  def app_link
    oauth_authorization_url(request_to_connect(client_id: CLAUDE_CODE, scope: "tuppence:read tuppence:rules tuppence:plans", redirect_uri: "http://localhost:#{port}/callback"))
  end
end
