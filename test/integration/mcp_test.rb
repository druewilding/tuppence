require "test_helper"

class McpTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include BankHelpers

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

  test "has tools which only read" do
    [-> { ask "tools/list" }, -> { ask_current "tools/list" }].each do |list_tools|
      list_tools.call

      assert_response :success
      assert_equal %w[list_categories summarise_payments safe_to_spend], result["tools"].pluck("name")

      result["tools"].each do |tool|
        assert_equal true, tool.dig("annotations", "readOnlyHint")
        assert_equal false, tool.dig("annotations", "destructiveHint")
        assert_match(/Use it (when|to)/, tool["description"])
      end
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

  test "lists categories, with what's in them" do
    account = add_account
    groceries = owner.accounts.categories.find_by!(name: "Groceries")
    add_movement("spending", "100", account:, category_id: groceries.id)
    add_movement("income", "30", account:, category_id: groceries.id)
    add_movement("spending", "5", account: add_account("Pounds", currency: "GBP"), category_id: groceries.id, date: 2.months.ago.to_date)
    add_movement("income", "900", account:)

    [method(:use), method(:use_current)].each do |use|
      use.call "list_categories"
      found = answer["categories"].index_by { |category| category.values_at("name", "kind") }
      assert_equal [3, ["70.00 DKK", "5.00 GBP"]], [found[%w[Groceries spending]]["payments"], found[%w[Groceries spending]]["totals"].pluck("formatted")]
      assert_equal [true, 1, ["900.00 DKK"]], found[["Uncategorised income", "income"]].then { [it["uncategorised"], it["payments"], it["totals"].pluck("formatted")] }
      assert_equal [0, []], found[%w[Fun spending]].values_at("payments", "totals")
    end

    use "list_categories", from: 1.month.ago.to_date.iso8601
    assert_equal 2, answer["categories"].find { |category| category["name"] == "Groceries" }["payments"]
  end

  test "gathers payments by shop, in parts" do
    fetch_payments(
      bank_payment("-100", "Example Shop", merchant_category_code: "5411", on: 3.days.ago.to_date),
      bank_payment("-300", "Example Shop", merchant_category_code: "5411"),
      bank_payment("-50", "Example Phones A/S")
    )

    [method(:use), method(:use_current)].each do |use|
      use.call "summarise_payments", limit: 1
      assert_equal [2, 3, 1, 0, nil], answer.values_at("payees_in_all", "payments_in_all", "next_offset", "hidden_names", "note")
      shop = answer["payees"].sole
      assert_equal ["Example Shop", "out", 2, "5411", ["Everyday"]], shop.values_at("name", "direction", "payments", "merchant_category_code", "accounts")
      assert_equal ["400.00 DKK", "100.00 DKK", "300.00 DKK"], shop.values_at("total", "smallest", "largest").pluck("formatted")
      assert_equal [{"name" => "Uncategorised spending", "kind" => "spending", "uncategorised" => true, "payments" => 2}], shop["categories"]
    end

    use "summarise_payments", limit: 1, offset: 1
    assert_equal ["Example Phones A/S", nil], [answer["payees"].sole["name"], answer["next_offset"]]
  end

  test "people's names are only shown to apps that may see them, and account numbers never are" do
    fetch_payments(bank_payment("-75", "Alex Example"), bank_payment("-20", "Sam Sample 1234 0001234567"))

    use "summarise_payments"
    assert_equal [nil, nil], answer["payees"].pluck("name")
    assert_equal 2, answer["hidden_names"]
    assert_includes answer["note"], "Connected apps"
    assert_no_match(/Alex|Sam|1234567/, response.body)

    ConnectedApp.last.update!(sees_names: true)
    use "summarise_payments"
    assert_equal ["Alex Example", "Sam Sample [number hidden]"], answer["payees"].pluck("name").sort
    assert_no_match "1234567", response.body
  end

  test "only shows an app its own owner's money" do
    stranger = User.create!(passkey_handle: "someone-else")
    add_movement("spending", "5", account: add_account(user: stranger), user: stranger)

    use "summarise_payments"
    assert_empty answer["payees"]
    use "list_categories"
    assert_equal 0, answer["categories"].sum { |category| category["payments"] }
  end

  test "explains dates it can't read" do
    %w[list_categories summarise_payments].each do |tool|
      use tool, from: "2026-02-31"
      assert_equal true, result["isError"]
      assert_match(/date/i, result.dig("content", 0, "text"))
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

  def use(tool, **arguments) = ask("tools/call", {name: tool, arguments:})

  def use_current(tool, **arguments) = ask_current("tools/call", {name: tool, arguments:}, "Mcp-Name" => tool)

  def answer
    assert_equal false, result["isError"], result["content"].to_s
    result["structuredContent"]
  end

  def fetch_payments(*payments)
    with_bank do |bank|
      bank.payments = payments
      bank_account = connect_bank(bank).bank_accounts.first
      bank_account.update!(account: add_account)
      BankFetch.new(bank_account).call
    end
  end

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
