require "test_helper"

class ConnectControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as_owner }

  test "gives this copy's own address" do
    with_address "https://tuppence.example.com/mcp" do
      get connect_url
      assert_addresses "https://tuppence.example.com/mcp"
      assert_select ".klods-alert", count: 0
    end
  end

  test "says when only this computer can use it, whatever address the page was opened at" do
    ["localhost", "127.0.0.1:3000", "app.localhost:4000"].each do |host|
      host! host
      sign_in_as_owner
      get connect_url

      assert_addresses "http://localhost:3000/mcp"
      assert_select ".klods-alert--info", text: /only works on the computer/
    end
  end

  test "says when apps can't connect because it's on another port" do
    host! "localhost:8080"
    sign_in_as_owner
    get connect_path
    assert_select ".klods-alert--warning", /port 8080, but my settings say 3000\. Start me again with PORT=8080/

    host! "localhost:3000"
    sign_in_as_owner
    get connect_path
    assert_select ".klods-alert--warning", count: 0
  end

  test "is in the sidebar of every page" do
    [root_url, connect_url].each do |url|
      get url
      assert_select "aside.klods-sidebar a[href='/connect']", text: "Connect an AI app"
    end

    assert_select "aside.klods-sidebar a[aria-current=page]", text: "Connect an AI app"
  end

  private

  def assert_addresses(address)
    assert_response :success
    commands = "claude mcp add --transport http tuppence #{address}\nclaude mcp login tuppence"
    # Copying this has to keep the apps that are already let in.
    setting = %(TUPPENCE_ALLOWED_APPS="#{CLAUDE} #{CLAUDE_CODE} https://app.example.com/client.json")
    assert_equal [address, commands, setting], css_select("pre").map(&:text)
  end

  def with_address(address)
    before = Rails.configuration.x.mcp_url
    Rails.configuration.x.mcp_url = address
    yield
  ensure
    Rails.configuration.x.mcp_url = before
  end
end
