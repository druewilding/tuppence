require "test_helper"

class ConnectControllerTest < ActionDispatch::IntegrationTest
  test "gives this copy's own address" do
    host! "tuppence.example.com"
    https!
    get connect_url

    assert_response :success
    assert_equal ["https://tuppence.example.com/mcp", "claude mcp add --transport http tuppence https://tuppence.example.com/mcp"], css_select("pre").map(&:text)
    assert_select ".klods-alert", count: 0
  end

  test "says when only this computer can reach it" do
    host! "localhost"
    get connect_url

    assert_select ".klods-alert", text: /only works on this computer/
  end

  test "is in the sidebar of every page" do
    [root_url, connect_url].each do |url|
      get url
      assert_select "aside.klods-sidebar a[href='/connect']", text: "Connect Claude"
    end

    assert_select "aside.klods-sidebar a[aria-current=page]", text: "Connect Claude"
  end
end
