require "test_helper"

class ConnectedAppsTest < ActionDispatch::IntegrationTest
  setup { sign_in_as_owner }

  test "shows each app, and when it was last used" do
    get connected_apps_url
    assert_select "main", /Nothing's connected yet/

    travel_to 3.days.ago do
      connect_app
      make_token(client_id: CLAUDE_CODE)
    end
    assert_equal 200, try_mcp(make_fresh(ConnectedApp.last))

    get connected_apps_url
    apps = css_select("main li").map { it.text.squish }
    assert_equal 2, apps.size
    assert_match(/Claude Code from claude\.ai Connected 3 days ago, last used less than a minute ago/, apps.first)
    assert_match(/Claude from claude\.ai Connected 3 days ago, last used 3 days ago/, apps.last)
  end

  test "disconnecting an app cuts it off at once" do
    tokens = connect_app
    delete connected_app_path(ConnectedApp.first)
    assert_redirected_to connected_apps_url
    follow_redirect!
    assert_select "[role=status]", "Disconnected Claude."

    assert_equal 401, try_mcp(tokens["access_token"])
    refresh(tokens["refresh_token"])
    assert_equal "invalid_grant", response.parsed_body["error"]
  end

  test "choosing whether an app sees people's names" do
    connect_app
    app = ConnectedApp.first
    get connected_apps_url
    assert_select "main li", /Only sees the names of businesses/

    patch connected_app_path(app), params: {connected_app: {sees_names: true}}
    assert app.reload.sees_names?
    follow_redirect!
    assert_select "main li", /Sees everyone's names/
    patch connected_app_path(app), params: {connected_app: {sees_names: false}}
    assert_not app.reload.sees_names?
  end

  test "an app that was allowed but never finished connecting isn't shown, and is cleared away" do
    allow_app
    get connected_apps_url
    assert_select "main", /Nothing's connected yet/

    travel 2.hours
    allow_app
    assert_equal 1, ConnectedApp.count
  end

  test "apps that can't ask any more aren't shown" do
    tokens = connect_app
    configuration = Rails.configuration.x
    settings, address = configuration.tuppence, configuration.mcp_url

    configuration.tuppence = settings.merge(allowed_apps: [CLAUDE_CODE])
    assert_not_shown
    configuration.tuppence = settings

    configuration.mcp_url = "https://tuppence.example.com/mcp"
    assert_not_shown
    # Without a resource, Doorkeeper would keep giving it tokens for the old address.
    refresh(tokens["refresh_token"])
    assert_equal "invalid_grant", response.parsed_body["error"]
    assert_equal 0, ConnectedApp.count
  ensure
    configuration.tuppence = settings
    configuration.mcp_url = address
  end

  private

  def assert_not_shown
    get connected_apps_url
    assert_select "main", /Nothing's connected yet/
  end

  # A working token for a connection that already exists.
  def make_fresh(connected_app)
    connected_app.access_tokens.create!(
      resource_owner_id: owner.id, application: connected_app.application, scopes: "tuppence:read",
      resource: mcp_address, expires_in: 60
    ).plaintext_token
  end
end
