# How AI apps get their own way in, with OAuth. Doorkeeper asks the owner, then gives the app tokens, and
# app/mcp/token_verifier.rb checks them on every request to /mcp.
#
# Apps don't register. Each one publishes a document about itself, and the address of that document is its client ID
# (a Client ID Metadata Document). Only the ones in TUPPENCE_ALLOWED_APPS are ever fetched or let in.

# Codes come back in the address, and in no other way. Doorkeeper's others need an inline script, which the content
# security policy blocks, or hide the code from the app's server.
Doorkeeper::GrantFlow.flows.delete(:authorization_code)
Doorkeeper::GrantFlow.register(
  :authorization_code,
  response_type_matches: "code",
  response_mode_matches: %w[query],
  response_type_strategy: Doorkeeper::Request::Code,
  grant_type_matches: "authorization_code",
  grant_type_strategy: Doorkeeper::Request::AuthorizationCode
)

Doorkeeper.configure do
  orm :active_record
  access_token_class "OauthAccessToken"
  access_grant_class "OauthAccessGrant"
  base_controller "ApplicationController"
  base_metal_controller "Oauth::EndpointController"

  # ApplicationController has already sent strangers to sign in.
  resource_owner_authenticator { Current.user }

  issuer Rails.configuration.x.root_url

  use_client_id_metadata_documents scopes: %w[tuppence:read tuppence:rules tuppence:sorting tuppence:transfers tuppence:plans tuppence:change_plans tuppence:buckets tuppence:expected tuppence:names tuppence:notes tuppence:about_you]
  allow_client_id_metadata_document ->(client_id) { Rails.configuration.x.tuppence.allowed_apps.include?(client_id) }
  client_authentication :none

  grant_flows %w[authorization_code]
  force_pkce
  pkce_code_challenge_methods %w[S256]
  # Apps on a computer, such as Claude Code, listen there for the answer, on any free port.
  allow_http_loopback_redirect_uris true
  force_ssl_in_redirect_uri true

  default_scopes "tuppence:read"
  optional_scopes "tuppence:rules", "tuppence:sorting", "tuppence:transfers", "tuppence:plans", "tuppence:change_plans", "tuppence:buckets", "tuppence:expected", "tuppence:names", "tuppence:notes", "tuppence:about_you"
  enforce_configured_scopes

  # Tokens only work at /mcp, so an app has to say that's what it wants one for.
  require_resource_indicator true
  resource_indicator_validator ->(resources, _client) { resources == [Rails.configuration.x.mcp_url] }

  authorization_code_expires_in 1.minute
  access_token_expires_in 1.hour
  use_refresh_token
  hash_token_secrets

  # Every token knows which connection it belongs to.
  custom_access_token_attributes [:connected_app_id]

  # Doorkeeper's page for apps to look up tokens. Only /mcp needs to, and it's right here.
  allow_token_introspection false
end
