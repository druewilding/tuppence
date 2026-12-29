require "test_helper"

class McpTest < ActionDispatch::IntegrationTest
  # Apps start with a handshake up to 2025-11-25. From 2026-07-28, each request says which version it speaks instead.
  HANDSHAKE_VERSION = "2025-11-25"
  CURRENT_VERSION = "2026-07-28"

  setup { @token = make_token.plaintext_token }

  test "starts a session with a handshake" do
    ask "initialize", {protocolVersion: HANDSHAKE_VERSION, capabilities: {}, clientInfo: {name: "test", version: "1"}}

    assert_response :success
    assert_equal HANDSHAKE_VERSION, result["protocolVersion"]
    assert_equal "Tuppence", result.dig("serverInfo", "title")
    assert_includes result["instructions"], "demo data"
    assert_nil response.headers["Mcp-Session-Id"]

    post_message({jsonrpc: "2.0", method: "notifications/initialized"})
    assert_response :accepted
  end

  test "introduces itself without a handshake" do
    ask_current "server/discover"

    assert_response :success
    assert_includes result["supportedVersions"], CURRENT_VERSION
    assert_includes result["instructions"], "demo data"
  end

  test "has one tool, which only reads" do
    [-> { ask "tools/list" }, -> { ask_current "tools/list" }].each do |list_tools|
      list_tools.call

      assert_response :success
      assert_equal ["safe_to_spend"], result["tools"].pluck("name")

      tool = result["tools"].first
      assert_equal true, tool.dig("annotations", "readOnlyHint")
      assert_equal false, tool.dig("annotations", "destructiveHint")
      assert_includes tool["description"], "Use it when"
    end
  end

  test "says what's safe to spend, and that it's made up" do
    call = {name: "safe_to_spend", arguments: {}}

    [-> { ask "tools/call", call }, -> { ask_current "tools/call", call, "Mcp-Name" => "safe_to_spend" }].each do |call_tool|
      call_tool.call

      assert_response :success
      assert_equal false, result["isError"]

      answer = result["structuredContent"]
      assert_equal true, answer["demo"]
      assert_includes answer["note"], "made-up"
      assert_equal(
        [
          {"minor_units" => 5_249_50, "currency" => "DKK", "formatted" => "5,249.50 DKK"},
          {"minor_units" => 247_31, "currency" => "GBP", "formatted" => "247.31 GBP"}
        ],
        answer["currencies"].pluck("safe_to_spend")
      )
      assert_equal answer, JSON.parse(result.dig("content", 0, "text"))
    end
  end

  test "works without cookies or a browser" do
    ask "tools/list", headers: {"User-Agent" => "curl/8.0"}

    assert_response :success
    assert_nil response.headers["Set-Cookie"]
  end

  test "refuses arguments the tool doesn't take" do
    ask "tools/call", {name: "safe_to_spend", arguments: {account: "savings"}}

    assert_equal true, result["isError"]
  end

  test "refuses tools and methods it doesn't have" do
    ask "tools/call", {name: "spend_everything", arguments: {}}
    assert_equal(-32602, error["code"])

    ask "money/print"
    assert_equal(-32601, error["code"])
  end

  test "refuses messages it can't read" do
    post_message "{not json"
    assert_response :bad_request
    assert_equal(-32700, error["code"])

    post_message [{jsonrpc: "2.0", id: 1, method: "tools/list"}]
    assert_response :bad_request

    post_message({jsonrpc: "2.0", id: 1, method: "tools/list"}, "Content-Type" => "text/plain")
    assert_response :unsupported_media_type
  end

  test "refuses versions it doesn't speak" do
    ask "tools/list", headers: {"MCP-Protocol-Version" => "1999-12-31"}

    assert_response :bad_request
  end

  test "has nothing to stream" do
    get "/mcp", headers: {"Accept" => "text/event-stream", "Authorization" => "Bearer #{@token}"}

    assert_response :method_not_allowed
  end

  test "refuses requests from other websites" do
    ask "tools/list", headers: {"Origin" => "https://evil.example.com"}
    assert_response :forbidden

    ask "tools/list", headers: {"Origin" => "http://localhost"}
    assert_response :success
  end

  test "refuses requests meant for another address" do
    host! "evil.example.com"
    ask "tools/list"

    assert_response :forbidden
  end

  test "answers to the host in the settings" do
    app = McpEndpoint.app(url: "https://tuppence.example.com/mcp")
    statuses = %w[tuppence.example.com other.example.com].map do |host|
      env = Rack::MockRequest.env_for("https://#{host}/mcp",
        :method => "POST",
        :input => {jsonrpc: "2.0", id: 1, method: "ping"}.to_json,
        "CONTENT_TYPE" => "application/json",
        "HTTP_ACCEPT" => "application/json",
        "HTTP_AUTHORIZATION" => "Bearer #{@token}",
        "HTTP_HOST" => host)
      app.call(env).first
    end

    assert_equal [200, 403], statuses
  end

  test "logs what went wrong, but not to the person asking" do
    log = StringIO.new
    Rails.logger.broadcast_to(logger = Logger.new(log))
    demo = SafeToSpend.method(:demo)
    SafeToSpend.define_singleton_method(:demo) { raise "secret details" }

    ask "tools/call", {name: "safe_to_spend", arguments: {}}

    assert_no_match "secret details", response.body
    assert_match "MCP error: RuntimeError", log.string
    assert_no_match "secret details", log.string
  ensure
    SafeToSpend.define_singleton_method(:demo, demo)
    Rails.logger.stop_broadcasting_to(logger)
  end

  private

  def ask(method, params = {}, headers: {})
    post_message({jsonrpc: "2.0", id: 1, method:, params:}, "MCP-Protocol-Version" => HANDSHAKE_VERSION, **headers)
  end

  def ask_current(method, params = {}, headers = {})
    about_the_app = {
      "io.modelcontextprotocol/protocolVersion" => CURRENT_VERSION,
      "io.modelcontextprotocol/clientInfo" => {name: "test", version: "1"},
      "io.modelcontextprotocol/clientCapabilities" => {}
    }
    post_message({jsonrpc: "2.0", id: 1, method:, params: params.merge(_meta: about_the_app)},
      "MCP-Protocol-Version" => CURRENT_VERSION, "Mcp-Method" => method, **headers)
  end

  def post_message(message, headers = {})
    message = message.to_json unless message.is_a?(String)
    post "/mcp", params: message,
      headers: {"Content-Type" => "application/json", "Accept" => "application/json, text/event-stream",
                "Authorization" => "Bearer #{@token}", **headers}
  end

  def result = response.parsed_body["result"]

  def error = response.parsed_body["error"]
end
