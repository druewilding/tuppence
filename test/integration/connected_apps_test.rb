require "test_helper"

class ConnectedAppsTest < ActionDispatch::IntegrationTest
  setup { sign_in_as_owner }

  test "shows each app, and when it was last used, and what it connected to" do
    get connect_url
    assert_select "main", /Nothing's connected yet/

    travel_to 3.days.ago do
      connect_app
      make_token(client_id: CLAUDE_CODE)
    end
    assert_equal 200, try_mcp(make_fresh(ConnectedApp.last))
    # One stays with the version it connected to, and the other is from before that was kept.
    first, last = ConnectedApp.order(:id).to_a
    assert_equal [Rails.configuration.x.version] * 2, [first, last].map(&:tuppence_version)
    first.update!(tuppence_version: nil)
    last.update!(tuppence_version: "0.9.0")

    get connect_url
    apps = css_select("main .connected-app").map { it.text.squish }
    assert_equal 2, apps.size
    assert_match(/Claude Code from claude\.ai Connected 3 days ago to Tuppence v0\.9\.0, last used less than a minute ago/, apps.first)
    assert_match(/Claude from claude\.ai Connected 3 days ago, last used 3 days ago/, apps.last)
  end

  test "it suggests what the connected apps can do, and hides the steps once there's one" do
    get connect_url
    assert_select ".klods-chat__line--you", ConnectHelper::ASKS.size
    assert_select "details.klods-details--button", 0
    assert_equal ["Connect an app", "What to ask", "What would you like the AI apps to know about you?", "How they talk to you"], css_select("main h2").map(&:text)

    make_token(scopes: "tuppence:read tuppence:buckets")
    get connect_url
    assert_select ".klods-chat__bubble", "Help me save €1,200 for a holiday in July"
    assert_select ".klods-chat__line--you", text: /rearrange my plan|just spent/, count: 0
    assert_equal ["Connected", "What to ask", "What would you like the AI apps to know about you?", "How they talk to you", "Connect another app"], css_select("main h2").map(&:text)
    assert_select "details.klods-details--button:not([open]) pre", /mcp/
  end

  test "disconnecting an app cuts it off at once" do
    tokens = connect_app
    delete connected_app_path(ConnectedApp.first)
    assert_redirected_to connect_url
    follow_redirect!
    assert_select "[role=status]", "Disconnected Claude."

    assert_equal 401, try_mcp(tokens["access_token"])
    refresh(tokens["refresh_token"])
    assert_equal "invalid_grant", response.parsed_body["error"]
  end

  test "choosing whether an app sees people's names" do
    connect_app
    app = ConnectedApp.first
    get connect_url
    assert_select "main .connected-app", /Doesn't see who you've paid or been paid by, unless it looks like a business/

    patch connected_app_path(app), params: {connected_app: {sees_names: true}}
    assert app.reload.sees_names?
    follow_redirect!
    assert_select "main .connected-app", /Sees everyone's names/
    patch connected_app_path(app), params: {connected_app: {sees_names: false}}
    assert_not app.reload.sees_names?
  end

  test "an app that was allowed but never finished connecting isn't shown, and is cleared away" do
    allow_app
    get connect_url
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
    get connect_url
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
