require "test_helper"

# An AI app's way in: finding out where to ask, being let in by the owner, and staying in.
class OauthTest < ActionDispatch::IntegrationTest
  METADATA_ADDRESS = "http://localhost:3000/.well-known/oauth-protected-resource/mcp"

  test "an app without a token is told where to get one" do
    assert_equal 401, try_mcp(nil)
    challenge = response.headers["WWW-Authenticate"]
    assert challenge.start_with?("Bearer ")
    assert_includes challenge, %(resource_metadata="#{METADATA_ADDRESS}")
    assert_includes challenge, %(scope="tuppence:read tuppence:rules tuppence:sorting tuppence:transfers tuppence:plans tuppence:change_plans tuppence:buckets tuppence:expected tuppence:names tuppence:notes tuppence:about_you")
    assert_nil response.parsed_body["result"]
  end

  test "the descriptions apps read say what they need" do
    get "/.well-known/oauth-protected-resource/mcp"
    assert_response :success
    assert_equal mcp_address, response.parsed_body["resource"]
    assert_equal "http://localhost:3000", response.parsed_body["authorization_servers"].first
    assert_equal ["tuppence:read", "tuppence:rules", "tuppence:sorting", "tuppence:transfers", "tuppence:plans", "tuppence:change_plans", "tuppence:buckets", "tuppence:expected", "tuppence:names", "tuppence:notes", "tuppence:about_you"], response.parsed_body["scopes_supported"]

    get "/.well-known/oauth-authorization-server"
    assert_response :success
    server = response.parsed_body
    assert_equal "http://localhost:3000", server["issuer"]
    assert_equal oauth_authorization_url, server["authorization_endpoint"]
    assert_equal oauth_token_url, server["token_endpoint"]
    assert_equal oauth_revoke_url, server["revocation_endpoint"]
    assert_equal ["S256"], server["code_challenge_methods_supported"]
    assert_equal ["none"], server["token_endpoint_auth_methods_supported"]
    assert_equal ["code"], server["response_types_supported"]
    assert_equal ["query"], server["response_modes_supported"]
    assert_equal %w[authorization_code refresh_token], server["grant_types_supported"]
    assert_equal true, server["client_id_metadata_document_supported"]
    assert_nil server["registration_endpoint"]
    assert_nil server["introspection_endpoint"]
  end

  test "the whole way in, from signing in to asking a question" do
    device = fake_device
    claim(device)
    delete sign_out_path

    get oauth_authorization_path(request_to_connect)
    assert_redirected_to sign_in_url
    post sign_in_path, params: {credential: answer_with_passkey(device)}
    assert_redirected_to oauth_authorization_url(request_to_connect)

    follow_redirect!
    assert_response :success
    assert_select "h1", "Can Claude talk to me?"
    assert_select "header", /Tuppence/
    assert_select "main .klods-list li", /Claude, from claude\.ai/
    assert_select "main .klods-list li", /can't change anything/
    assert_select "main .klods-list li", /Back to claude\.ai/
    assert_no_match(/form-action/, response.headers["Content-Security-Policy"])
    assert_match(/script-src 'self' 'nonce-/, response.headers["Content-Security-Policy"])
    assert_equal 0, ConnectedApp.count

    fields = css_select("form[method=post]").find { it.css("[name=_method]").none? && it.text.include?("Allow") }
      .css("input").to_h { [it["name"], it["value"]] }
    post oauth_authorization_path, params: fields
    answer = URI.parse(response.location)
    assert_equal CALLBACK, "#{answer.scheme}://#{answer.host}#{answer.path}"
    answer = Rack::Utils.parse_query(answer.query)
    assert_equal ["app-state", "http://localhost:3000"], answer.values_at("state", "iss")

    reset!
    host! "localhost"
    tokens = swap_code(answer["code"])
    assert_response :success
    assert_equal ["Bearer", 3600, "tuppence:read"], tokens.values_at("token_type", "expires_in", "scope")
    assert_match(/no-store/, response.headers["Cache-Control"])
    assert_nil response.headers["Set-Cookie"]
    assert_equal 200, try_mcp(tokens["access_token"])
    assert_includes response.parsed_body["result"]["tools"].pluck("name"), "summarise_payments"
  end

  test "looking after rules is a box that can be unticked" do
    sign_in_as_owner
    both = "tuppence:read tuppence:rules"
    get oauth_authorization_path(request_to_connect(scope: both))
    assert_select "input[type=checkbox][name='also[]'][value='tuppence:rules'][form=allow][checked]:not([disabled])"
    assert_select "form#allow[method=post]"
    # What it can't do without is ticked, can't be unticked, and isn't sent.
    assert_select "main .klods-list li input[type=checkbox][checked][disabled]:not([name])", 1

    assert_equal "tuppence:read", connect_app(scope: both)["scope"]
    assert_equal "tuppence:read", connect_app(scope: both, also: ["tuppence:write"])["scope"]
    get connect_path
    assert_select "main .connected-app", text: /Can add, change and remove your rules/, count: 0

    tokens = connect_app(scope: both, also: ["tuppence:rules"])
    assert_equal both, tokens["scope"]
    assert_equal both, refresh(tokens["refresh_token"])["scope"]
    get connect_path
    assert_select "main .connected-app", text: /Can add, change and remove your rules/, count: 1
  end

  test "each box is separate" do
    sign_in_as_owner
    all = "tuppence:read tuppence:rules tuppence:sorting tuppence:transfers tuppence:plans"
    get oauth_authorization_path(request_to_connect(scope: all))
    assert_select "input[type=checkbox][name='also[]'][checked]", 4
    assert_equal "tuppence:read tuppence:plans", connect_app(scope: all, also: ["tuppence:plans"])["scope"]
    get connect_path
    assert_select "main .connected-app", text: /Can make plans until payday/, count: 1
    assert_select "main .connected-app", text: /Can add, change and remove your rules/, count: 0
  end

  test "sorting payments and transfers are separate" do
    sign_in_as_owner
    both = "tuppence:read tuppence:sorting tuppence:transfers"
    {"tuppence:sorting" => /Can put single payments in categories/, "tuppence:transfers" => /Can say which payments are transfers(?!,)/}.each do |scope, words|
      assert_equal "tuppence:read #{scope}", connect_app(scope: both, also: [scope])["scope"]
      get connect_path
      assert_select "main .connected-app", text: words, count: 1
    end
  end

  test "an app needs another permission as well to use accounts outside Tuppence" do
    sign_in_as_owner
    %w[tuppence:rules tuppence:sorting].each do |other|
      scope = "tuppence:read tuppence:transfers #{other}"
      assert_equal scope.split.sort, connect_app(scope:, also: ["tuppence:transfers", other])["scope"].split.sort
      get connect_path
      assert_select "main .connected-app", text: /Can say which payments are transfers, including to and from accounts outside Tuppence/, count: 1
      ConnectedApp.destroy_all
    end
  end

  test "making plans and changing them are separate" do
    sign_in_as_owner
    assert_equal "tuppence:read tuppence:change_plans", connect_app(scope: "tuppence:read tuppence:plans tuppence:change_plans", also: ["tuppence:change_plans"])["scope"]
    get connect_path
    assert_select "main .connected-app", text: /Can see and change what's in your plan/, count: 1
    assert_select "main .connected-app", text: /Can make plans until payday/, count: 0
  end

  test "ticking the box gives nothing the app didn't ask for" do
    sign_in_as_owner
    get oauth_authorization_path(request_to_connect)
    assert_select "input[name='also[]']", false
    tokens = connect_app(also: ["tuppence:rules"])
    assert_equal "tuppence:read", tokens["scope"]
    refresh(tokens["refresh_token"], scope: "tuppence:read tuppence:rules")
    assert_nil response.parsed_body["access_token"]
  end

  test "seeing people's names is a box that isn't ticked to start with" do
    sign_in_as_owner
    get oauth_authorization_path(request_to_connect(sees_names: "1"))
    assert_select "input[type=checkbox][name=sees_names][value='1'][form=allow]:not([checked]):not([disabled])", 1
    assert_select "main small", text: /can still show it names/, count: 0

    # Leaving it unticked doesn't hide the names that the other boxes say they show.
    %w[tuppence:rules tuppence:change_plans tuppence:buckets tuppence:expected tuppence:names tuppence:notes tuppence:about_you].each do |scope|
      get oauth_authorization_path(request_to_connect(scope: "tuppence:read #{scope}"))
      assert_select "main small", text: /can still show it names that are in your rules, your plan, your buckets, the payments you're expecting, your own names for payments, your notes or what you've written about yourself/, count: 1
    end

    connect_app
    assert_not ConnectedApp.last.sees_names?
    # It's for this connection only, and lasts when the app gets its next token.
    tokens = connect_app(sees_names: "1")
    refresh(tokens["refresh_token"])
    assert_equal [false, true], ConnectedApp.order(:id).map(&:sees_names?)
    get connect_path
    assert_select "main .connected-app", text: /Sees everyone's names/, count: 1
  end

  test "the owner is asked every time" do
    sign_in_as_owner
    connect_app
    get oauth_authorization_path(request_to_connect)
    assert_select "h1", "Can Claude talk to me?"
    assert_equal 1, ConnectedApp.count

    # The looser security policy is only for that page.
    get connect_path
    assert_includes response.headers["Content-Security-Policy"], "form-action 'self'"
  end

  test "saying no tells the app, and gives it nothing" do
    sign_in_as_owner
    delete oauth_authorization_path, params: request_to_connect
    assert response.location.start_with?("#{CALLBACK}?")
    assert_includes response.location, "error=access_denied"
    assert_equal 0, OauthAccessGrant.count + ConnectedApp.count
  end

  test "nobody but the owner can say yes" do
    owner
    assert_nil allow_app_as_stranger
    assert_redirected_to sign_in_url
    assert_equal 0, OauthAccessGrant.count
  end

  test "Claude Code can use any port on this computer" do
    sign_in_as_owner
    %w[http://localhost:51234/callback http://127.0.0.1:8765/callback http://localhost/callback].each do |redirect_uri|
      code = allow_app(client_id: CLAUDE_CODE, redirect_uri:)
      assert response.location.start_with?(redirect_uri), redirect_uri
      tokens = swap_code(code, client_id: CLAUDE_CODE, redirect_uri:)
      assert_equal 200, try_mcp(tokens["access_token"])
    end
  end

  test "codes are only sent to the app's own address" do
    sign_in_as_owner
    wrong = {
      CLAUDE => ["https://evil.example.com/callback", "#{CALLBACK}/", "#{CALLBACK}?x=1", "https://claude.ai:8443/api/mcp/auth_callback",
        "http://claude.ai/api/mcp/auth_callback", "https://user@claude.ai/api/mcp/auth_callback", "http://localhost:3000/callback", "", nil],
      CLAUDE_CODE => ["http://localhost:51234/elsewhere", "https://localhost/callback", "http://localhost.evil.example.com/callback",
        "http://192.168.1.5/callback", "http://x@localhost:51234/callback", "javascript:alert(1)", CALLBACK]
    }
    wrong.each do |client_id, addresses|
      addresses.each do |redirect_uri|
        AttemptLimits::STORE.clear
        params = request_to_connect(client_id:, redirect_uri:)
        [-> { get oauth_authorization_path(params) }, -> { post oauth_authorization_path, params: },
          -> { delete oauth_authorization_path, params: }].each do |try|
          try.call
          assert_not response.redirect?, "#{redirect_uri.inspect} was redirected to"
          assert_select "h1", "I can't connect that app"
        end
      end
    end
    assert_equal 0, OauthAccessGrant.count
  end

  test "an app that isn't in the settings isn't let in, or even looked up" do
    sign_in_as_owner
    ConnectedAppHelpers::Internet.fetched.clear
    [STRANGER, "http://169.254.169.254/latest", "https://claude.ai/oauth/other", "nonsense", nil].each do |client_id|
      get oauth_authorization_path(request_to_connect(client_id:, redirect_uri: "https://evil.example.com/callback"))
      assert_select "h1", "I can't connect that app"
      allow_app(client_id:, redirect_uri: "https://evil.example.com/callback")
      assert_not response.redirect?
    end
    assert_empty ConnectedAppHelpers::Internet.fetched
    assert_equal 0, Doorkeeper::Application.count
  end

  test "an app taken out of the settings is cut off" do
    sign_in_as_owner
    tokens = connect_app
    settings = Rails.configuration.x.tuppence
    Rails.configuration.x.tuppence = settings.merge(allowed_apps: [CLAUDE_CODE])

    assert_equal 401, try_mcp(tokens["access_token"])
    assert_refused { refresh(tokens["refresh_token"]) }
  ensure
    Rails.configuration.x.tuppence = settings
  end

  test "an app has to use PKCE, with S256" do
    sign_in_as_owner
    [{code_challenge: nil}, {code_challenge: nil, code_challenge_method: nil}, {code_challenge_method: nil},
      {code_challenge: VERIFIER, code_challenge_method: "plain"}].each do |changes|
      get oauth_authorization_path(request_to_connect(**changes))
      assert_select "h1", "I can't connect that app"
      assert_nil allow_app(**changes)
    end
  end

  test "an app has to ask for /mcp here, and for what it can have" do
    sign_in_as_owner
    [{resource: nil}, {resource: "https://tuppence.example.net/mcp"}, {resource: "http://localhost:3000"},
      {scope: "tuppence:write"}, {scope: "tuppence:read tuppence:write"},
      {response_type: "token"}, {response_mode: "form_post"}, {response_mode: "fragment"}].each do |changes|
      assert_nil allow_app(**changes), changes
    end
    assert_equal 0, OauthAccessGrant.count
  end

  test "a code is no use without the right verifier, address, app or resource" do
    sign_in_as_owner
    [{code_verifier: nil}, {code_verifier: "wrong"}, {code_verifier: CHALLENGE}, {redirect_uri: "https://claude.ai/other"},
      {redirect_uri: nil}, {client_id: CLAUDE_CODE}, {client_id: STRANGER}, {client_id: nil},
      {resource: "https://tuppence.example.net/mcp"}].each do |changes|
      swap_code(allow_app, **changes)
      assert_includes 400..401, response.status, changes.to_s
      assert_nil response.parsed_body["access_token"], changes.to_s
    end
    assert_equal 0, OauthAccessToken.count
  end

  test "a code expires after a minute" do
    sign_in_as_owner
    code = allow_app
    travel 61.seconds
    assert_refused { swap_code(code) }
  end

  test "using a code twice ends the connection, even once its token has been replaced" do
    sign_in_as_owner
    code = allow_app
    tokens = refresh(swap_code(code)["refresh_token"])
    assert_equal 200, try_mcp(tokens["access_token"])

    assert_refused { swap_code(code) }
    assert_cut_off tokens
  end

  test "someone who only has a used code can't end the connection with it" do
    sign_in_as_owner
    code = allow_app
    tokens = swap_code(code)
    swap_code(code, code_verifier: "wrong")
    assert_equal 200, try_mcp(tokens["access_token"])
  end

  test "a token expires after an hour, and can be swapped for another" do
    sign_in_as_owner
    first = connect_app
    travel 61.minutes
    assert_equal 401, try_mcp(first["access_token"])
    assert_includes response.headers["WWW-Authenticate"], 'error="invalid_token"'
    assert_includes response.headers["WWW-Authenticate"], "resource_metadata="

    second = refresh(first["refresh_token"], resource: mcp_address)
    assert_response :success
    assert_equal 200, try_mcp(second["access_token"])
    assert_not_equal first["refresh_token"], second["refresh_token"]
    assert_equal 1, ConnectedApp.count
  end

  test "swapping a token stops the old one" do
    sign_in_as_owner
    first = connect_app
    refresh(first["refresh_token"])
    assert_equal 401, try_mcp(first["access_token"])
  end

  test "using a refresh token twice ends the connection" do
    sign_in_as_owner
    other = connect_app
    first = connect_app
    second = refresh(first["refresh_token"])
    third = refresh(second["refresh_token"])

    assert_refused { refresh(first["refresh_token"]) }
    assert_cut_off third
    assert_equal 200, try_mcp(other["access_token"])
  end

  test "a refresh token that arrives twice at once ends the connection" do
    sign_in_as_owner
    tokens = connect_app
    original = OauthAccessToken.instance_method(:with_lock)
    # As if another request had just used it, after this one checked.
    OauthAccessToken.define_method(:with_lock) do |&block|
      OauthAccessToken.where(id:).update_all(revoked_at: 1.second.ago)
      original.bind_call(self, &block)
    end
    assert_refused { refresh(tokens["refresh_token"]) }
    assert_equal 0, ConnectedApp.count
  ensure
    OauthAccessToken.remove_method(:with_lock)
  end

  test "removing an app while it's asking for a new token gives it nothing" do
    sign_in_as_owner
    tokens = connect_app
    original = OauthAccessToken.instance_method(:with_lock)
    OauthAccessToken.define_method(:with_lock) do |&block|
      ConnectedApp.destroy_all
      original.bind_call(self, &block)
    end
    assert_refused { refresh(tokens["refresh_token"]) }
    assert_equal 0, OauthAccessToken.count
  ensure
    OauthAccessToken.remove_method(:with_lock)
  end

  test "a refresh token is no use to another app, for another resource or for more access" do
    sign_in_as_owner
    [{client_id: CLAUDE_CODE}, {client_id: STRANGER}, {client_id: nil}, {resource: "https://tuppence.example.net/mcp"},
      {scope: "tuppence:write"}].each do |changes|
      refresh(connect_app["refresh_token"], **changes)
      assert_includes 400..401, response.status, changes.to_s
      assert_nil response.parsed_body["access_token"], changes.to_s
    end
    assert_refused { refresh("nonsense") }
  end

  test "an app that hasn't asked anything for 90 days is cut off" do
    sign_in_as_owner
    tokens = connect_app
    travel 91.days
    assert_refused { refresh(tokens["refresh_token"]) }
    assert_equal 0, ConnectedApp.count
  end

  test "an app that's used now and then stays connected" do
    sign_in_as_owner
    tokens = connect_app
    3.times do
      travel 60.days
      tokens = refresh(tokens["refresh_token"])
      assert_equal 200, try_mcp(tokens["access_token"])
    end
  end

  test "an app can disconnect itself, but not another app" do
    sign_in_as_owner
    tokens = connect_app
    post oauth_revoke_path, params: {token: tokens["refresh_token"], client_id: CLAUDE_CODE}
    post oauth_revoke_path, params: {token: tokens["refresh_token"]}
    assert_equal 200, try_mcp(tokens["access_token"])

    post oauth_revoke_path, params: {token: tokens["refresh_token"], client_id: CLAUDE}
    assert_response :success
    assert_cut_off tokens
  end

  test "/mcp refuses tokens that aren't for it, or don't allow enough" do
    elsewhere = make_token(resource: "https://tuppence.example.net/mcp").plaintext_token
    assert_equal 401, try_mcp(elsewhere)

    powerless = make_token(scopes: "other").plaintext_token
    assert_equal 403, try_mcp(powerless)
    assert_includes response.headers["WWW-Authenticate"], 'error="insufficient_scope"'
    assert_equal 403, try_mcp(make_token(scopes: "tuppence:rules").plaintext_token)
    assert_includes response.headers["WWW-Authenticate"], "resource_metadata="
  end

  test "/mcp refuses anything else sent as a token" do
    token = make_token
    ["nonsense", "\xFF", token.token, token.plaintext_refresh_token, start_session.token].each do |other|
      assert_equal 401, try_mcp(other), other.inspect
    end
    sign_in_as_owner
    assert_equal 401, try_mcp(nil)
    post "/mcp?access_token=#{token.plaintext_token}", params: "{}", headers: {"Content-Type" => "application/json"}
    assert_response :unauthorized
  end

  test "a link can't choose which connection it joins" do
    sign_in_as_owner
    connect_app
    existing = ConnectedApp.first
    connect_app(connected_app_id: existing.id)
    assert_equal 1, existing.access_tokens.count
    assert_equal 2, ConnectedApp.count
  end

  test "only hashes are stored, and secrets stay out of the log" do
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    Rails.logger.broadcast_to(logger)
    sign_in_as_owner
    get oauth_authorization_path(request_to_connect(state: "SECRET-STATE"))
    code = allow_app(state: "SECRET-STATE")
    first = swap_code(code)
    second = refresh(first["refresh_token"])
    try_mcp(second["access_token"])
    post oauth_revoke_path, params: {token: second["refresh_token"], client_id: CLAUDE_CODE}

    secrets = [code, VERIFIER, CHALLENGE, "SECRET-STATE", *first.values_at("access_token", "refresh_token"), *second.values_at("access_token", "refresh_token")]
    stored = (OauthAccessGrant.all + OauthAccessToken.all).map { it.attributes.except("code_challenge").to_json }.join
    assert_includes log.string, "/oauth/token"
    secrets.each do |secret|
      assert secret.present?
      # The app's challenge is stored to check it, and isn't secret there.
      assert_not_includes stored, secret
      # Debug lines about the database aren't written in production.
      assert_not_includes log.string.lines.grep_v(/oauth_access|TRANSACTION/).join, secret
    end
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end

  test "too many tries are stopped" do
    60.times { refresh("nonsense") }
    assert_response :bad_request
    refresh("nonsense")
    assert_response :too_many_requests
    assert response.headers["Retry-After"]

    AttemptLimits::STORE.clear
    61.times { post oauth_revoke_path, params: {token: "nonsense", client_id: CLAUDE} }
    assert_response :too_many_requests

    sign_in_as_owner
    21.times { get oauth_authorization_path(request_to_connect) }
    assert_response :too_many_requests
    assert_select "[role=alert]", /Wait a few minutes/
  end

  private

  def allow_app_as_stranger
    post oauth_authorization_path, params: request_to_connect
    Rack::Utils.parse_query(URI.parse(response.location).query)["code"]
  end

  def assert_refused
    answer = yield
    assert_response :bad_request
    assert_equal "invalid_grant", answer["error"]
  end

  def assert_cut_off(tokens)
    assert_equal 401, try_mcp(tokens["access_token"])
    assert_refused { refresh(tokens["refresh_token"]) }
  end
end
