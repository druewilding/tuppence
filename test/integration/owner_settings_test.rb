require "test_helper"

# What the owner chooses to see, on the settings page. SettingsTest is about the server's own settings.
class OwnerSettingsTest < ActionDispatch::IntegrationTest
  include LedgerHelpers

  setup do
    sign_in_as_owner
    @account = add_account
  end

  test "both are on to start with, and the cog leads to them" do
    get root_url
    assert_select ".menu__end a[aria-label=Settings][href=?]", settings_path
    get settings_url
    assert_select ".menu__cog[aria-current=page]"
    assert_select "[role=switch][aria-checked=true]", 2
    assert_select "form[data-turbo-confirm]", 0
  end

  test "turning AI features off hides them everywhere" do
    add_movement("spending", "10", account: @account, description: "Snack")
    pages = [to_sort_index_url, rules_url, shops_url, new_plan_url]
    pages.each do |page|
      get page
      assert_select "summary", "Your AI app can help"
      assert_select "aside a[href=?]", connect_path
    end

    turn "ai_features", false
    follow_redirect!
    assert_select "[role=status]", "AI features are off now."
    assert_select "#ai_features[aria-checked=false]"
    assert_select "#number_labels[aria-checked=true]"
    [root_url, *pages].each do |page|
      get page
      assert_response :success
      assert_select "a[href=?]", connect_path, 0
      assert_no_match(/AI app/, css_select("body").text)
    end

    turn "ai_features", true
    get rules_url
    assert_select "summary", "Your AI app can help"
  end

  test "turning AI features off cuts off every app, and asks first" do
    tokens = connect_app
    make_token(client_id: CLAUDE_CODE)
    get settings_url
    assert_select "form[data-turbo-confirm*='disconnects Claude and Claude Code,']"

    assert_select "input[name='apps[]']", 2
    turn "ai_features", false, apps: ConnectedApp.ids
    assert_equal 0, ConnectedApp.count
    assert_equal 401, try_mcp(tokens["access_token"])
    assert_equal "invalid_grant", refresh(tokens["refresh_token"])["error"]

    turn "ai_features", true
    assert_equal 401, try_mcp(tokens["access_token"])
  end

  test "an app that connected since the page was opened isn't cut off without asking" do
    known = make_token(client_id: CLAUDE_CODE).connected_app
    make_token
    turn "ai_features", false, apps: [known.id]
    assert owner.reload.ai_features?
    assert_equal 2, ConnectedApp.count
    follow_redirect!
    assert_select "[role=alert]", /still on, as Claude connected since/
    assert_select "form[data-turbo-confirm*='disconnects Claude and Claude Code,']"

    turn "ai_features", false, apps: ConnectedApp.ids
    assert_not owner.reload.ai_features?
    assert_equal 0, ConnectedApp.count
  end

  test "no app can connect while AI features are off" do
    code = allow_app
    turn "ai_features", false
    assert_equal "invalid_grant", swap_code(code)["error"]

    get oauth_authorization_path, params: request_to_connect
    assert_redirected_to settings_url
    follow_redirect!
    assert_select "main", /AI features are off/
    assert_nil allow_app
    assert_redirected_to settings_url
    get connect_url
    assert_redirected_to settings_url
    assert_equal 0, ConnectedApp.count

    # Even if one was being let in at that very moment, it can't ask anything, and is gone when they're turned on again.
    token = make_token
    assert_equal 401, try_mcp(token.plaintext_token)
    turn "ai_features", true
    assert_equal 401, try_mcp(token.plaintext_token)
    assert_equal 0, ConnectedApp.count
  end

  test "what an app has already changed can still be seen and undone" do
    RuleChange.add([owner.category_rules.new(words: "example", category: category("Fun"))], user: owner, app_name: "Claude")
    turn "ai_features", false
    get rules_url
    assert_select "h2", "What AI apps have changed"
    assert_select "form button", /Undo/
  end

  test "turning number labels off hides how much is waiting" do
    movements = Array.new(2) { |i| add_movement("spending", "10", account: @account, description: "Snack #{i}") }
    owner.expected_payments.create!(name: "Lunch", amount: "5", account: @account, paid_on: Date.current)
    get root_url
    assert_select ".menu-count", 2
    assert_select "main strong", "2 payments to sort"

    turn "number_labels", false
    get root_url
    assert_select ".menu-count", 0
    assert_select "main strong", "Some payments to sort"
    patch to_sort_path(movements.first), params: {category_id: category("Fun").id}, as: :turbo_stream
    assert_select "turbo-stream[target=to-sort-said]"
    assert_select "turbo-stream[target=to-sort-count]", 0

    get root_url
    assert_select "main strong", "1 payment to sort"
  end

  test "anything else is refused" do
    [{}, {user: {passkey_handle: "mine"}}, {user: {ai_features: ""}}, {user: "ai_features"}].each do |params|
      patch settings_path, params: params
      assert_response :bad_request
    end
    assert owner.reload.ai_features?
  end

  private

  def turn(name, on, apps: [])
    patch settings_path, params: {user: {name => on}, apps:}
    assert_redirected_to settings_url
  end

  def category(name) = owner.accounts.categories.find_by!(name:)
end
