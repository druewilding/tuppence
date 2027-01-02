require "test_helper"

# What the owner would like AI apps to know about them: who sees it, what apps can do to it, and how the owner undoes that.
class AboutOwnerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as_owner
    allow "about_you"
  end

  test "the owner writes it, and every answer has it for the apps they let see it" do
    get connect_url
    assert_select "h2#about-you", "What would you like the AI apps to know about you?"
    assert_select "main", text: /None of your apps can see this yet/, count: 0
    use "list_categories"
    assert answer.key?("about_owner")
    assert_nil answer["about_owner"]

    write "Biscuit is my rabbit\r\nMy card is 12345678\r\n"
    assert_redirected_to connect_url
    assert_equal "Biscuit is my rabbit\nMy card is 12345678", owner.reload.about_owner
    use "list_categories"
    assert_equal "Biscuit is my rabbit\nMy card is [number hidden]", answer["about_owner"]
    assert_equal answer, JSON.parse(response.parsed_body.dig("result", "content", 0, "text"))

    # Two numbers on lines of their own aren't one long one.
    write "We're off to Japan in July 2027\n25 May is Sam's birthday"
    use "change_about_owner", remove: ["25 May is Sam's birthday"]
    assert_equal [["25 May is Sam's birthday"], "We're off to Japan in July 2027"], answer.values_at("removed", "about_owner")
    write "Biscuit is my rabbit"

    write "a" * (User::MOST_ABOUT + 1)
    assert_response :unprocessable_content
    assert_select "main", /Keep this to 2000 characters/
    # The other form on the page leaves it alone.
    patch connect_url, params: {user: {ai_style: "gentle", ai_style_words: ""}}
    assert_match(/Biscuit/, owner.reload.about_owner)
  end

  test "an app needs the owner's permission to see it or change it" do
    owner.update!(about_owner: "Biscuit is my rabbit")
    ConnectedApp.destroy_all
    allow "notes"
    get connect_url
    assert_select "main", /None of your apps can see this yet/
    use "list_categories"
    assert_not answer.key?("about_owner")
    assert_match(/hasn't let you see or change/, refusal(add: ["I have a cat"]))
    assert_no_match(/Biscuit/, response.body)
    assert_equal ["Biscuit is my rabbit", 0], [owner.reload.about_owner, AboutChange.count]
  end

  test "an app adds lines and takes them out, and the owner undoes it" do
    owner.update!(about_owner: "Biscuit is my  rabbit\n\nI have a cat")
    use "change_about_owner", add: ["I play the piano\nwith Sam", "i have a cat"], remove: ["Biscuit is my rabbit"]
    assert_equal [["I play the piano with Sam"], ["Biscuit is my rabbit"], "I have a cat\nI play the piano with Sam"], answer.values_at("added", "removed", "about_owner")
    use "change_about_owner", add: ["I have a cat"]
    assert_equal [[], [], 1], [*answer.values_at("added", "removed"), AboutChange.count]
    use "change_about_owner", add: ["Biscuit is my old rabbit"]

    first, second = AboutChange.order(:id).to_a
    get connect_url
    assert_select "strong", text: "Claude changed this", count: 2
    assert_select "small", /Took out: “Biscuit is my\s+rabbit”/
    assert_select "form[action=?]", about_change_path(first), 0
    delete about_change_url(first)
    assert_match(/has changed since then/, flash[:alert])
    [second, first].each do |change|
      delete about_change_url(change)
      assert_match(/Undone/, flash[:notice])
    end
    assert_equal "Biscuit is my  rabbit\n\nI have a cat", owner.reload.about_owner
    delete about_change_url(first)
    assert_match(/has changed since then/, flash[:alert])
  end

  test "an app can't lose what it can't see, or go over what there's room for" do
    about = "My card is 12345678\n#{"a" * 1900}"
    owner.update!(about_owner: about)
    {{remove: ["My card is [number hidden]"]} => /long number/, {remove: ["My card is 12345678"]} => /long number/, {remove: ["My card is 12345679"]} => /long number/, {add: ["My card is 12345678"]} => /long number/, {remove: ["I have a dog"]} => /no line that says “I have a dog”/, {add: ["b" * 200]} => /only room for 2000 characters/,
     {add: ["Hello"], remove: ["I have a dog"]} => /Nothing was changed/, {} => /at least one line/}.each { |arguments, words| assert_match words, refusal(**arguments) }
    assert_equal [about, 0], [owner.reload.about_owner, AboutChange.count]
  end

  test "saving the form keeps what an app has added since it was opened, unless the owner changed it too" do
    owner.update!(about_owner: "I have a cat\nand a dog")
    get connect_url
    assert_select "input[type=hidden][name='user[about_owner_was]']", 1
    use "change_about_owner", add: ["Biscuit is my rabbit"]
    write "I have a cat\r\nand a dog", was: "I have a cat\r\nand a dog"
    assert_match(/Biscuit/, owner.reload.about_owner)
    write "", was: owner.about_owner
    assert_nil owner.reload.about_owner
  end

  private

  def write(words, was: owner.about_owner.to_s) = patch(connect_url, params: {user: {about_owner: words, about_owner_was: was}})

  def allow(*scopes)
    @token = make_token(scopes: ["tuppence:read", *scopes.map { "tuppence:#{it}" }].join(" ")).plaintext_token
  end

  def use(tool, **arguments)
    post "/mcp", params: {jsonrpc: "2.0", id: 1, method: "tools/call", params: {name: tool, arguments:}}.to_json,
      headers: {"Content-Type" => "application/json", "Accept" => "application/json, text/event-stream", "MCP-Protocol-Version" => "2025-11-25", "Authorization" => "Bearer #{@token}"}
  end

  def refusal(**arguments)
    use "change_about_owner", **arguments
    assert_equal true, response.parsed_body.dig("result", "isError"), response.body
    response.parsed_body.dig("result", "content", 0, "text")
  end

  def answer
    result = response.parsed_body["result"]
    assert_equal false, result["isError"], result["content"].to_s
    result["structuredContent"]
  end
end
