# Tuppence's remote MCP server: the front door for Claude and other AI apps, at /mcp. It isn't a controller, so
# cookies, forgery checks and browser checks don't apply to it.
module McpEndpoint
  INSTRUCTIONS = "Tuppence looks after its owner's money. It's just getting started: every figure is made-up demo data, so say so when you use one."

  # The app for the routes to use. It refuses requests meant for any address but this host and localhost, and
  # requests from other websites.
  def self.app(host:)
    MCP::Server::Transports::StreamableHTTPTransport.new(
      server,
      allowed_hosts: [host],
      # Each request stands alone, and gets one plain answer. Nothing holds a connection open.
      stateless: true,
      enable_json_response: true,
      serve_subscriptions_listen: false
    )
  end

  def self.server
    MCP::Server.new(
      name: "tuppence",
      title: "Tuppence",
      version: "0.1.0",
      instructions: INSTRUCTIONS,
      tools: [SafeToSpendTool],
      configuration: MCP::Configuration.new(
        validate_tool_call_results: true,
        exception_reporter: ->(error, _context) { log(error) }
      )
    )
  end

  # The gem says nothing about errors by default. The request isn't logged, since it could be about someone's money.
  def self.log(error)
    cause = error.cause || error
    Rails.logger.error("MCP error: #{cause.class} at #{cause.backtrace&.first}")
  end
end
