# A pretend AI app, for connecting to Tuppence in tests.
module ConnectedAppHelpers
  CLAUDE = "https://claude.ai/oauth/mcp-oauth-client-metadata"
  CLAUDE_CODE = "https://claude.ai/oauth/claude-code-client-metadata"
  STRANGER = "https://evil.example.com/app.json"
  CALLBACK = "https://claude.ai/api/mcp/auth_callback"

  # What each app publishes about itself, as copied from claude.ai on 29 December 2026.
  DOCUMENTS = {
    CLAUDE => {
      client_name: "Claude", redirect_uris: [CALLBACK],
      grant_types: ["authorization_code", "refresh_token", "urn:ietf:params:oauth:grant-type:jwt-bearer"]
    },
    CLAUDE_CODE => {
      client_name: "Claude Code", redirect_uris: ["http://localhost/callback", "http://127.0.0.1/callback"],
      grant_types: ["authorization_code", "refresh_token"], application_type: "native"
    },
    STRANGER => {client_name: "Claude", redirect_uris: ["https://evil.example.com/callback"]}
  }.to_h do |client_id, document|
    [client_id, {client_id:, client_uri: "https://claude.ai", response_types: ["code"], token_endpoint_auth_method: "none", **document}]
  end

  # Stands in for the internet, and remembers what was fetched.
  module Internet
    mattr_accessor :fetched, default: []

    def fetch(url)
      Internet.fetched << url
      DOCUMENTS.fetch(url) { raise Doorkeeper::HttpFetcher::FetchError, "tests don't use the internet" }.to_json
    end
  end
  Doorkeeper::HttpFetcher.prepend(Internet)

  VERIFIER = "a-verifier-that-only-the-app-knows-until-it-swaps-its-code"
  CHALLENGE = Base64.urlsafe_encode64(Digest::SHA256.digest(VERIFIER), padding: false)

  def mcp_address = Rails.configuration.x.mcp_url

  # What an app sends its owner's browser to Tuppence with.
  def request_to_connect(**changes)
    {
      client_id: CLAUDE, redirect_uri: CALLBACK, response_type: "code", state: "app-state", scope: "tuppence:read",
      code_challenge: CHALLENGE, code_challenge_method: "S256", resource: mcp_address, **changes
    }.compact
  end

  # Says yes to an app, and returns the code it's given. The owner has to be signed in.
  def allow_app(**changes)
    post oauth_authorization_path, params: request_to_connect(**changes)
    Rack::Utils.parse_query(URI.parse(response.location).query)["code"] if response.redirect?
  end

  def swap_code(code, **changes)
    post oauth_token_path, params: {
      grant_type: "authorization_code", code:, client_id: CLAUDE, redirect_uri: CALLBACK, code_verifier: VERIFIER,
      resource: mcp_address, **changes
    }.compact
    response.parsed_body
  end

  def refresh(token, **changes)
    post oauth_token_path, params: {grant_type: "refresh_token", refresh_token: token, client_id: CLAUDE, **changes}
    response.parsed_body
  end

  # The whole way in, returning the tokens.
  def connect_app(**) = swap_code(allow_app(**))

  # Makes a token without the way in, for tests about something else.
  def make_token(user: owner, scopes: "tuppence:read", resource: mcp_address, client_id: CLAUDE)
    application = Doorkeeper::OAuth::ClientIdMetadataDocument.application(client_id)
    OauthAccessToken.create!(
      connected_app: ConnectedApp.start(user:, application:), resource_owner_id: user.id, application:, scopes:,
      resource:, expires_in: 1.hour.to_i, use_refresh_token: true
    )
  end

  # Asks /mcp something small, to see whether it lets the app in.
  def try_mcp(token, **headers)
    headers["Authorization"] = "Bearer #{token}" if token
    post "/mcp", params: {jsonrpc: "2.0", id: 1, method: "tools/list", params: {}}.to_json,
      headers: {"Content-Type" => "application/json", "Accept" => "application/json, text/event-stream",
                "MCP-Protocol-Version" => "2025-11-25", **headers}
    response.status
  end
end
