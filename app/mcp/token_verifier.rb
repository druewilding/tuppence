# Checks the token an app sends with each request to /mcp. The mcp gem calls it.
class TokenVerifier < MCP::Server::OAuth::TokenVerifier
  def verify(token)
    found = OauthAccessToken.by_token(token)
    unless found&.accessible? && found.resource == Rails.configuration.x.mcp_url && found.connected_app.active?
      # The app sees this. It's the same whatever was wrong, so it gives nothing away.
      raise MCP::Server::OAuth::InvalidTokenError, "The access token is invalid or has expired"
    end

    unless found.scopes.exists?(McpEndpoint::SCOPE)
      raise MCP::Server::OAuth::InsufficientScopeError.new("The access token doesn't allow this", required_scopes: [McpEndpoint::SCOPE])
    end

    found.connected_app.used
    MCP::Server::OAuth::AccessToken.new(
      token:,
      client_id: found.application.uid,
      scopes: found.scopes.to_a,
      expires_at: found.expires_at.to_i,
      subject: found.resource_owner_id.to_s,
      resource: found.resource,
      claims: {"connected_app_id" => found.connected_app_id}
    )
  end
end
