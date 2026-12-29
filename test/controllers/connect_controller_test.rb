require "test_helper"

class ConnectControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as_owner }

  test "gives this copy's own address" do
    with_host_setting "tuppence.example.com" do
      host! "tuppence.example.com"
      https!
      sign_in_as_owner
      get connect_url
    end

    assert_addresses "https://tuppence.example.com/mcp"
    assert_select ".klods-alert", count: 0
  end

  test "gives an address without HTTPS on this computer, even in production" do
    # In production, Rails treats every request as HTTPS, as a proxy is meant to be handling it.
    get "/connect", headers: {"Host" => "localhost:3000", "HTTPS" => "on"}

    assert_addresses "http://localhost:3000/mcp"
    assert_select ".klods-alert", text: /only works on the computer/
  end

  test "never gives an address that the MCP server refuses" do
    %w[192.168.1.5:3000 app.localhost:3000 127.0.0.1:3000].each do |host|
      get "/connect", headers: {"Host" => host}

      assert_addresses "http://localhost:3000/mcp"
      assert_select ".klods-alert", text: /only works on the computer/
    end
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
    assert_equal [address, "claude mcp add --transport http tuppence #{address}"], css_select("pre").map(&:text)
  end

  def with_host_setting(host)
    settings = Rails.configuration.x.tuppence
    Rails.configuration.x.tuppence = settings.merge(host:)
    yield
  ensure
    Rails.configuration.x.tuppence = settings
  end
end
