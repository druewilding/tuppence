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

  test "how apps talk starts as cheeky, and can be changed" do
    get connect_url
    assert_select "input[name='user[ai_style]']", 5
    assert_select "input[name='user[ai_style]'][checked]", 1
    assert_select "input[value=cheeky][checked]"

    choose_style "gentle"
    assert_redirected_to connect_url
    follow_redirect!
    assert_select "[role=status]", /Saved/
    assert_select "input[value=gentle][checked]"
  end

  test "the owner's own style needs words, which are kept if they choose another" do
    choose_style "own", " \r\n "
    assert_response :unprocessable_content
    assert_select "input[value=own][checked]"
    assert_select "main", /Write how you'd like your app to talk/
    assert_select "aside.klods-sidebar a[aria-current=page]", text: "AI apps"
    assert_select "aside.klods-sidebar a[href='#style']"
    assert_equal "cheeky", owner.reload.ai_style

    choose_style "own", "a" * (AiStyle::MOST_WORDS + 1)
    assert_response :unprocessable_content

    choose_style "own", "Like a pirate.\r\nShort."
    assert_equal ["own", "Like a pirate.\nShort."], [owner.reload.ai_style, owner.ai_style_words]
    choose_style "strict", "Like a pirate."
    assert_equal ["strict", "Like a pirate."], [owner.reload.ai_style, owner.ai_style_words]
  end

  test "a style that doesn't exist is refused, and so is any while AI features are off" do
    choose_style "rude"
    assert_response :unprocessable_content
    owner.update!(ai_features: false)
    choose_style "strict"
    assert_redirected_to settings_url
    assert_equal "cheeky", owner.reload.ai_style
  end

  test "is in the sidebar of every page" do
    [root_url, connect_url].each do |url|
      get url
      assert_select "aside.klods-sidebar a[href='/connect']", text: "AI apps"
    end

    assert_select "aside.klods-sidebar a[aria-current=page]", text: "AI apps"
  end

  private

  def choose_style(style, words = "")
    patch connect_path, params: {user: {ai_style: style, ai_style_words: words}}
  end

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
