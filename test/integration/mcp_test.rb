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
    assert_equal ["Tuppence", Rails.configuration.x.version], result["serverInfo"].values_at("title", "version")
    assert_includes result["instructions"], "real money"
    assert_nil response.headers["Mcp-Session-Id"]

    post_message({jsonrpc: "2.0", method: "notifications/initialized"})
    assert_response :accepted
  end

  test "introduces itself without a handshake" do
    ask_current "server/discover"

    assert_response :success
    assert_includes result["supportedVersions"], CURRENT_VERSION
    assert_includes result["instructions"], "real money"
  end

  test "has tools, which say whether they change anything" do
    [-> { ask "tools/list" }, -> { ask_current "tools/list" }].each do |list_tools|
      list_tools.call

      assert_response :success
      assert_equal %w[list_categories summarise_payments find_payments show_trends show_bills_ahead safe_to_spend start_plan show_plan change_plan list_buckets work_out_saving change_buckets list_expected_payments add_expected_payments tick_off_expected_payment remove_expected_payments list_rules preview_rules add_rules change_rules remove_rules preview_sorting sort_payments list_transfers preview_transfers answer_transfers name_payments write_notes change_about_owner], result["tools"].pluck("name")

      result["tools"].each do |tool|
        assert_equal %w[start_plan change_plan change_buckets add_expected_payments tick_off_expected_payment remove_expected_payments add_rules change_rules remove_rules sort_payments answer_transfers name_payments write_notes change_about_owner].exclude?(tool["name"]), tool.dig("annotations", "readOnlyHint")
        assert_equal %w[change_plan change_buckets remove_expected_payments change_rules remove_rules write_notes change_about_owner].include?(tool["name"]), tool.dig("annotations", "destructiveHint")
        assert_match(/Use it (when|to)/, tool["description"])
      end
    end
  end

  test "an app that connected before an update can still use an answer with something new in it" do
    account = add_account("Here", starting_balance: "1000")
    Plan.start(owner, account_ids: [account.id], ends_on: 10.days.from_now.to_date)
    [[method(:ask), method(:use)], [method(:ask_current), method(:use_current)]].each do |ask, use|
      ask.call "tools/list"
      result["tools"].each { |tool| assert_no_match(/"additionalProperties":false/, tool["outputSchema"].to_json, tool["name"]) }
      # Tuppence still says no to anything it doesn't know from an app.
      assert result["tools"].all? { |tool| tool.dig("inputSchema", "additionalProperties") == false }
      remembered = result["tools"].find { |tool| tool["name"] == "safe_to_spend" }["outputSchema"]

      use.call "safe_to_spend"
      newer = answer.merge("new" => 1, "plan" => answer["plan"].merge("new" => 1), "accounts" => answer["accounts"].map { |some| some.merge("new" => {"newer" => 1}) })
      assert_nothing_raised { MCP::Tool::OutputSchema.new(remembered).validate_result(newer) }
      assert_raises(MCP::Tool::OutputSchema::ValidationError) { MCP::Tool::OutputSchema.new(remembered).validate_result(newer.except("accounts")) }
      # It never sends something it hasn't described.
      assert_raises(MCP::Tool::OutputSchema::ValidationError) { SafeToSpendTool.output_schema.validate_result(newer) }
      assert_nothing_raised { SafeToSpendTool.output_schema.validate_result(answer) }
    end
  end

  test "every answer says how the owner wants to be talked to, as soon as they've chosen" do
    ask "tools/list"
    assert result["tools"].all? { |tool| tool.dig("outputSchema", "properties", "style") }
    ask "initialize", {protocolVersion: HANDSHAKE_VERSION, capabilities: {}, clientInfo: {name: "test", version: "1"}}
    assert_includes result["instructions"], "style"

    [method(:use), method(:use_current)].each do |use|
      owner.update!(ai_style: "cheeky")
      use.call "list_categories"
      assert_match(/Be cheeky.*never the amounts.*serious problems/m, answer["style"])
      assert_equal answer, JSON.parse(result.dig("content", 0, "text"))

      owner.update!(ai_style: "strict")
      use.call "safe_to_spend"
      assert_match(/Be strict/, answer["style"])

      owner.update!(ai_style: "own", ai_style_words: "Talk like a pirate called 12345678")
      use.call "show_trends"
      assert_match(/\ATalk like a pirate called \[number hidden\].*never the amounts/m, answer["style"])

      owner.update!(ai_style: "none")
      use.call "list_categories"
      assert_equal "Talk as you usually do, and drop any style you were given earlier.", answer["style"]
    end
  end

  test "says what's safe to spend, going by the plan" do
    account = add_account("Everyday 1234567", starting_balance: "1000")
    add_account("Rainy day", kind: "savings", starting_balance: "50")
    plan = Plan.start(owner, account_ids: [account.id], ends_on: 10.days.from_now.to_date)
    plan.lines.destroy_all
    plan.lines.create!(kind: "bill", name: "Alex Example", amount: "200", account:)
    plan.lines.create!(kind: "category", name: "Eating out", amount: "100", account:, category: owner.accounts.categories.find_by!(name: "Eating out"))

    [method(:use), method(:use_current)].each do |use|
      use.call "safe_to_spend"
      assert_equal({"until" => 10.days.from_now.to_date.iso8601, "days_left" => 11, "page" => "http://localhost:3000/plans/#{plan.id}"}, answer["plan"])
      assert_equal [["700.00kr", "0.00kr", "700.00kr"]], answer["totals"].map { |total| total.values_at("safe_to_spend", "still_to_arrive", "once_it_arrives").pluck("formatted") }
      assert_equal [["Eating out", "100.00kr", "0.00kr", "63.63kr"]],
        answer["totals"].sole["everyday_categories"].map { |category| [category["name"], *category.values_at("left", "over", "per_week").pluck("formatted")] }
      everyday, rainy = answer["accounts"]
      assert_equal "Everyday [number hidden]", everyday["name"]
      assert_equal %w[1,000.00kr 700.00kr 200.00kr 100.00kr 0.00kr],
        everyday.values_at("balance", "safe_to_spend", "still_to_pay", "for_everyday_spending", "put_aside").pluck("formatted")
      assert_equal [["Eating out", "100.00kr"]], everyday["everyday_categories"].map { |category| [category["name"], category["left"]["formatted"]] }
      assert_equal %w[name kind balance], rainy.keys
      # A line in the plan could have someone's name.
      assert_no_match(/Alex|1234567/, response.body)
      assert_equal answer, JSON.parse(result.dig("content", 0, "text"))
    end
  end

  test "says what's safe to spend for only one currency, or some accounts" do
    here, abroad = add_account("Here", starting_balance: "1000"), add_account("Abroad", currency: "GBP", starting_balance: "500")
    add_account("Rainy day", kind: "savings")
    plan = Plan.start(owner, account_ids: [here.id, abroad.id], ends_on: 10.days.from_now.to_date)
    plan.lines.destroy_all
    # What's sent to the other one still counts.
    plan.lines.create!(kind: "transfer", name: "Send to Abroad", amount: "200", arriving: "20", account: here, to_account: abroad)

    use "safe_to_spend", currency: "DKK"
    assert_equal ["Here", "Rainy day"], answer["accounts"].pluck("name")
    assert_equal ["800.00kr"], answer["totals"].map { |total| total["safe_to_spend"]["formatted"] }
    assert_no_match(/GBP|Abroad/, response.body)

    plan.lines.create!(kind: "bill", name: "Example Storage", amount: "510", account: abroad)
    use "safe_to_spend", currency: "GBP"
    assert_equal ["waiting", "£0.00", "£10.00", nil], answer["accounts"].sole.then { |some| [some["plan_status"], some["safe_to_spend"]["formatted"], some["once_it_arrives"]["formatted"], some["short_by"]] }
    plan.lines.last.update!(amount: "600")
    use "safe_to_spend", currency: "GBP"
    assert_equal ["short", "£0.00", "-£80.00", "£80.00"], answer["accounts"].sole.then { |some| [some["plan_status"], *some.values_at("safe_to_spend", "once_it_arrives", "short_by").pluck("formatted")] }
    assert_not answer["accounts"].sole.key?("runs_short")
    plan.lines.last.update!(amount: "510", due_on: Date.current + 3)
    use_current "safe_to_spend", currency: "GBP"
    day = (Date.current + 3).iso8601
    assert_equal({"on" => day, "by" => "£10.00", "worst_on" => day, "worst_by" => "£10.00", "may_come_too_late" => "£20.00", "enough_if_in_time" => true}, formatted(answer["accounts"].sole["runs_short"]))
    assert_no_match "Example Storage", response.body
    plan.lines.last.destroy!

    use_current "safe_to_spend", accounts: ["abroad"]
    assert_equal ["Abroad"], answer["accounts"].pluck("name")
    assert_equal [["£500.00", "£520.00"]], answer["totals"].map { |total| total.values_at("safe_to_spend", "once_it_arrives").pluck("formatted") }

    [[{accounts: ["Nowhere"]}, /no open account/], [{currency: "EUR"}, /in EUR/], [{accounts: ["Here"], currency: "GBP"}, /in GBP/]].each do |arguments, words|
      use "safe_to_spend", **arguments
      assert_equal true, result["isError"]
      assert_match words, result.dig("content", 0, "text")
    end
  end

  test "part of an account's name is enough if only one has it" do
    ["Lunar: Spending", "AL: Spending", "AL: Bills", "Bills"].each { |name| add_account(name) }
    {"lunar" => "Lunar: Spending", "spending AL" => "AL: Spending", "bills" => "Bills"}.each do |part, name|
      use "safe_to_spend", accounts: [part]
      assert_equal [name], answer["accounts"].pluck("name")
    end
    {"AL" => /more than one.*AL: Bills and AL: Spending/, "Lun" => /no open account/, "!" => /no open account/}.each do |part, words|
      use "safe_to_spend", accounts: [part]
      assert_equal true, result["isError"], part
      assert_match words, result.dig("content", 0, "text")
    end
  end

  test "doesn't guess what's safe to spend without a plan" do
    add_account(starting_balance: "1000")
    use "safe_to_spend"
    assert_nil answer["plan"]
    assert_empty answer["totals"]
    assert_includes answer["note"], "no plan"
    assert_includes answer["note"], "on Tuppence's Plan page"
    assert_equal ["Everyday"], answer.dig("suggested_plan", "accounts")
    allow_plans
    use "safe_to_spend"
    assert_includes answer["note"], "start_plan"
    assert_equal %w[name kind balance], answer["accounts"].sole.keys
  end

  test "making a plan needs the owner's permission" do
    add_account
    [nil, "tuppence:read tuppence:rules"].each do |scopes|
      @token = make_token(scopes:).plaintext_token if scopes
      use "start_plan", accounts: ["Everyday"], until: 20.days.from_now.to_date.iso8601
      assert_equal true, result["isError"]
      assert_match(/box about plans/, result.dig("content", 0, "text"))
    end
    assert_equal 0, Plan.count
  end

  test "makes a plan until payday, but only when there isn't one" do
    allow_plans
    account = add_account("Everyday 1234567", starting_balance: "1000")
    add_account("Rainy day", kind: "savings")
    until_day = 20.days.from_now.to_date
    use_current "start_plan", accounts: ["everyday [number hidden]"], until: until_day.iso8601
    plan = owner.plans.sole
    assert_equal [until_day, [account.id], "Claude"], [plan.ends_on, plan.account_ids, plan.made_by]
    assert_equal [until_day.iso8601, "1,000.00kr", nil], [answer.dig("plan", "until"), answer["totals"].sole.dig("safe_to_spend", "formatted"), answer["note"]]
    assert_no_match "1234567", response.body
    get answer.dig("plan", "page")
    assert_redirected_to sign_in_url

    use "start_plan", accounts: ["Rainy day"], until: until_day.iso8601
    assert_equal true, result["isError"]
    assert_match(/already a plan/, result.dig("content", 0, "text"))
    assert_equal [plan], owner.plans.to_a

    # On payday it's time for the next one.
    travel_to until_day.noon
    allow_plans
    use "safe_to_spend"
    assert_includes answer["note"], "ends today"
    assert_includes answer["note"], "paid for anything in the last few days"
    assert_equal ["Everyday [number hidden]"], answer.dig("suggested_plan", "accounts")
    use "start_plan", accounts: ["Rainy day"], until: 30.days.from_now.to_date.iso8601
    assert_equal ["Rainy day"], answer["accounts"].select { |some| some["safe_to_spend"] }.pluck("name")
    assert_equal 2, owner.plans.count
  end

  test "says what's wrong with a plan it can't make" do
    allow_plans
    add_account
    add_account("Card 1234567")
    add_account("Card 7654321")
    add_account("Old").close
    day = 20.days.from_now.to_date.iso8601
    {["Nowhere", day] => /no open account called “Nowhere”/, ["Old", day] => /no open account/, ["Card [number hidden]", day] => /more than one/,
     ["Everyday", Date.current.iso8601] => /payday needs to be in the next few months/, ["Everyday", "2030-01-01"] => /payday needs/, ["Everyday", "2027-02-31"] => /real ones/}.each do |(name, until_day), words|
      use "start_plan", accounts: [name], until: until_day
      assert_equal true, result["isError"], name
      assert_match words, result.dig("content", 0, "text")
    end
    assert_equal 0, Plan.count
  end

  test "seeing and changing a plan needs a permission of its own" do
    start_empty_plan
    allow_plans
    {"show_plan" => {}, "change_plan" => {add: [{name: "Dentist", minor_units: 100, currency: "DKK"}]}}.each do |tool, arguments|
      use tool, **arguments
      assert_equal true, result["isError"], tool
      assert_match(/box about changing their plan/, result.dig("content", 0, "text"))
    end
    assert_equal [0, 0], [PlanLine.count, PlanChange.count]
  end

  test "there has to be a plan to show or change" do
    add_account
    allow_changing_plans
    [["show_plan", {}], ["change_plan", {remove: [1]}]].each do |tool, arguments|
      use tool, **arguments
      assert_match(/no plan until payday/, result.dig("content", 0, "text"))
    end
  end

  test "adds, changes and takes out things in a plan, all at once" do
    plan, account = start_empty_plan
    food = plan.lines.create!(kind: "category", name: "Eating out", amount: "2000", account:, category: spending("Eating out"))
    gym = plan.lines.create!(kind: "bill", name: "Gym 12345678", amount: "300", account:)
    allow_changing_plans
    use_current "show_plan"
    assert_equal [["Eating out", "2,000.00kr"], ["Gym [number hidden]", "300.00kr"]], answer["items"].map { |item| [item["name"], item["left"]["formatted"]] }
    assert_equal "7,700.00kr", answer["accounts"].sole.dig("left", "formatted")
    assert_no_match(/12345678|1234567/, response.body)

    day = 5.days.from_now.to_date.iso8601
    use "change_plan", add: [{name: "Dentist", minor_units: 800_00, currency: "DKK", due_on: day}, {everyday_category: "shopping", minor_units: 500_00, currency: "DKK"}],
      change: [{id: food.id, minor_units: 1500_00}], remove: [gym.id]
    assert_equal [["Eating out", "category", "1,500.00kr", nil], ["Dentist", "other", "800.00kr", day], ["Shopping", "category", "500.00kr", nil]],
      answer["items"].map { |item| [*item.values_at("name", "kind"), item["amount"]["formatted"], item["due_on"]] }
    assert_equal "7,200.00kr", answer["accounts"].sole.dig("left", "formatted")
    assert_equal answer, JSON.parse(result.dig("content", 0, "text"))
    assert_equal ["Claude", %w[added added changed removed]], plan.plan_changes.sole.then { |change| [change.app_name, change.parts.map(&:kind)] }
  end

  test "a change with a problem changes nothing, and says why" do
    plan, account = start_empty_plan
    abroad = add_account("Abroad", currency: "GBP")
    plan.accounts << abroad
    add_account("Rainy day", kind: "savings")
    food = plan.lines.create!(kind: "category", name: "Eating out", amount: "2000", account:, category: spending("Eating out"))
    send = plan.lines.create!(kind: "transfer", name: "Send abroad", amount: "1000", account:, to_account: abroad, arriving_minor_units: 110_00)
    good = {name: "Dentist", minor_units: 800_00, currency: "DKK"}
    allow_changing_plans
    {
      {} => /say what to add/,
      {remove: [999]} => /nothing in the plan with the id 999/,
      {remove: [food.id], change: [{id: food.id, minor_units: 1}]} => /only be there once/,
      {change: [{id: food.id}]} => /say what to change/,
      {change: [{id: food.id, times: 2}]} => /one amount/,
      {change: [{id: food.id, minor_units: -1}]} => /less than zero/,
      {change: [{id: food.id, arriving_minor_units: 1}]} => /doesn't change currency/,
      {change: [{id: send.id, minor_units: 2000_00}]} => /how much would arrive too/,
      {add: [good, {minor_units: 1, currency: "DKK"}]} => /either a name or an everyday_category/,
      {add: [good, good.merge(minor_units: 0)]} => /needs an amount/,
      {add: [good, good.merge(name: "  ")]} => /can't be blank/,
      {add: [good.merge(currency: "EUR")]} => /no account in the plan is in EUR/,
      {add: [good.merge(account: "Abroad")]} => /in GBP, not DKK/,
      {add: [good.merge(account: "Rainy day")]} => /isn't in the plan/,
      {add: [good.merge(account: "Nowhere")]} => /no open account called/,
      {add: [good.merge(to_account: "Abroad")]} => /how much would arrive/,
      {add: [good.merge(minor_units: -1, to_account: "Abroad")]} => /less than zero/,
      {add: [good.merge(due_on: 2.months.from_now.to_date.iso8601)]} => /for the next plan/,
      {add: [good.merge(due_on: "2027-02-31")]} => /real ones/,
      {add: [{everyday_category: "Nonsense", minor_units: 1, currency: "DKK"}]} => /no spending category/,
      {add: [{everyday_category: "Eating out", minor_units: 1, currency: "DKK"}]} => /already has Eating out/,
      {add: [{everyday_category: "Fun", minor_units: 1, currency: "DKK"}] * 2} => /already has Fun/
    }.each do |arguments, words|
      use "change_plan", **arguments
      assert_equal true, result["isError"], arguments.to_s
      assert_match words, result.dig("content", 0, "text")
    end
    assert_equal [[2000_00, 1000_00], 0], [plan.lines.reload.map(&:minor_units), PlanChange.count]

    # A category can be taken out and added again in one go, and both amounts of a transfer changed together.
    use "change_plan", remove: [food.id], add: [{everyday_category: "Eating out", minor_units: 5_00, currency: "DKK"}], change: [{id: send.id, minor_units: 2000_00, arriving_minor_units: 225_00}]
    assert_equal [["Send abroad", "£225.00"], ["Eating out", nil]], answer["items"].map { |item| [item["name"], item.dig("arriving", "formatted")] }
  end

  test "asks which account when several could be meant" do
    plan, = start_empty_plan
    plan.accounts << add_account("Pocket")
    allow_changing_plans
    use "change_plan", add: [{name: "Dentist", minor_units: 800_00, currency: "DKK"}]
    assert_match(/Everyday \[number hidden\] or Pocket/, result.dig("content", 0, "text"))
    use "change_plan", add: [{name: "Dentist", minor_units: 800_00, currency: "DKK", account: "pocket", times: 2}, {name: "Refund", minor_units: -50_00, currency: "DKK", account: "pocket"}]
    assert_equal [["Pocket", 2], ["Pocket", 1]], answer["items"].map { |item| item.values_at("account", "times") }
  end

  test "a plan can't be used to guess who the owner paid" do
    plan, account = start_empty_plan
    allow_changing_plans(also: "tuppence:expected")
    line = {name: "Alex Example", minor_units: 200_00, currency: "DKK"}
    use "change_plan", add: [line]
    travel 1.minute
    add_movement("spending", "200", account:, description: "Alex Example")
    use "show_plan"
    assert_equal [false], answer["items"].pluck("done")

    app = ConnectedApp.last
    app.update!(sees_names: true)
    use "show_plan"
    assert_equal [true], answer["items"].pluck("done")

    # One that's gone might be back.
    app.destroy!
    assert_not plan.reload.progress.leaving(plan.lines.sole).finished?
    # The owner saying something about it makes it theirs.
    assert plan.revise(ends_on: plan.ends_on, lines: {plan.lines.sole.id.to_s => {"amount" => "210"}})
    assert plan.reload.progress.leaving(plan.lines.sole).finished?
  end

  test "a transfer in a plan can't be used to guess who the owner expects to pay" do
    plan, account = start_empty_plan
    plan.accounts << add_account("Pocket")
    owner.expected_payments.create!(name: "Alex Example", amount: "200", account:, paid_on: Date.current)
    allow_changing_plans
    use "change_plan", add: [{name: "Alex Example", minor_units: 200_00, currency: "DKK", account: "Everyday [number hidden]", to_account: "Pocket"}]
    assert_equal [["0.00kr", false]], answer["items"].map { |item| [item["used"]["formatted"], item["done"]] }
  end

  test "a plan can't be used to guess part of a hidden number, even by an app that sees names" do
    _, account = start_empty_plan
    allow_changing_plans(also: "tuppence:expected")
    ConnectedApp.last.update!(sees_names: true)
    use "change_plan", add: [{name: "1234", minor_units: 200_00, currency: "DKK"}, {name: "4321", minor_units: 90_00, currency: "DKK"}]
    travel 1.minute
    add_movement("spending", "200", account:, description: "Alex Example 1234 5678")
    owner.expected_payments.create!(name: "Sam Example 4321 8765", amount: "90", account:, paid_on: Date.current)
    use "show_plan"
    assert_equal [false, false], answer["items"].pluck("done")
    use "change_plan", add: [{name: "Alex Example", minor_units: 200_00, currency: "DKK"}]
    assert_equal [false, false, true], answer["items"].pluck("done")
  end

  test "money moved to the owner's own account ticks off an app's line with its name" do
    _, account = start_empty_plan
    savings = add_account("Rainy day", kind: "savings")
    allow_changing_plans
    use "change_plan", add: [{name: "Rainy day", minor_units: 500_00, currency: "DKK"}]
    left = answer["accounts"]
    travel 1.minute
    owner.movements.new(kind: "transfer").record(description: "Transfer", date: Date.current, from: account, to: savings, amount: dkk(500_00), arriving: dkk(500_00))
    use "show_plan"
    assert_equal [[true], left], [answer["items"].pluck("done"), answer["accounts"]]
  end

  test "an expected payment only ticks off an app's line if that app may see it" do
    _, account = start_empty_plan
    owner.expected_payments.create!(name: "Alex Example", amount: "200", account:, paid_on: Date.current)
    {nil => false, "tuppence:expected" => true}.each do |also, done|
      allow_changing_plans(also:)
      PlanLine.delete_all
      use "change_plan", add: [{name: "Alex Example", minor_units: 200_00, currency: "DKK"}]
      assert_equal [done], answer["items"].pluck("done")
    end
  end

  test "expecting payments needs the owner's permission" do
    add_account
    allow_plans
    {"list_expected_payments" => {}, "add_expected_payments" => {payments: [{name: "Example", minor_units: 100, currency: "DKK"}]},
     "tick_off_expected_payment" => {id: 1, payment_id: 1}, "remove_expected_payments" => {ids: [1]}}.each do |tool, arguments|
      use tool, **arguments
      assert_equal true, result["isError"], tool
      assert_match(/box about payments/, result.dig("content", 0, "text"))
    end
    assert_equal 0, ExpectedPayment.count
  end

  test "keeps money back for what the owner says they've spent, and ticks it off" do
    allow_expecting
    account = add_account("Everyday 1234567", starting_balance: "10000")
    plan = Plan.start(owner, account_ids: [account.id], ends_on: 20.days.from_now.to_date)
    plan.lines.destroy_all
    add_account("Rainy day", kind: "savings")
    use_current "add_expected_payments", payments: [
      {name: "Cecilie's", minor_units: 2500_00, currency: "DKK", category: "eating out", paid_on: Date.yesterday.iso8601},
      {name: "Cinema", minor_units: 192_00, currency: "DKK"}
    ]
    # The one in the plan, as they didn't say.
    assert_equal [["Cecilie's", "2,500.00kr", "Eating out", "Everyday [number hidden]", []], ["Cinema", "192.00kr", nil, "Everyday [number hidden]", []]],
      answer["waiting"].map { |some| [some["name"], some["amount"]["formatted"], *some.values_at("category", "account", "might_be")] }
    assert_equal ["Claude"], owner.expected_payments.distinct.pluck(:made_by)

    use "safe_to_spend"
    assert_equal ["7,308.00kr", "2,692.00kr"], answer["totals"].sole.values_at("safe_to_spend", "spent_but_not_arrived").pluck("formatted")
    assert_equal({"waiting" => 2, "may_have_arrived" => 0}, answer["expected_payments"])

    # Only an app that may see them hears about them, but it still gets the right amount.
    allowed = @token
    allow_plans
    use "safe_to_spend"
    assert_equal "7,308.00kr", answer["totals"].sole.dig("safe_to_spend", "formatted")
    assert_no_match(/spent_but_not_arrived|expected_payments/, response.body)

    # Nor does it get the day of one from when the account runs out.
    vet = owner.expected_payments.create!(name: "Example Vet", amount: "9000", account:, paid_on: 3.days.from_now.to_date)
    use "safe_to_spend"
    assert_no_match(/runs_short/, response.body)
    @token = allowed
    use "safe_to_spend"
    assert_equal vet.paid_on.iso8601, answer["accounts"].first.dig("runs_short", "on")
    vet.destroy!

    add_movement("spending", "2450", account:, description: "Cecilie's")
    payment = add_movement("spending", "192", account:, description: "Alex Example")
    use "safe_to_spend"
    assert_equal({"waiting" => 2, "may_have_arrived" => 2}, answer["expected_payments"])
    use "list_expected_payments"
    # Neither payment is from a bank, so nothing says that they aren't to a person, and they aren't ticked off by themselves.
    assert_equal [], answer["arrived"]
    cinema = answer["waiting"].find { |some| some["name"] == "Cinema" }
    assert_equal [[payment.id, nil]], cinema["might_be"].map { |some| some.values_at("payment_id", "name") }
    assert_no_match(/Alex|1234567/, response.body)

    use "tick_off_expected_payment", id: cinema["id"], payment_id: payment.id
    assert_equal "Cinema", answer.dig("arrived", "name")
    assert_equal "Claude", ExpectedPayment.find(cinema["id"]).ticked_by
    use "tick_off_expected_payment", id: cinema["id"], payment_id: payment.id
    assert_equal true, result["isError"]

    use "remove_expected_payments", ids: owner.expected_payments.waiting.ids
    assert_equal ["Cecilie's"], answer["removed"]
    use "safe_to_spend"
    assert_nil answer["expected_payments"]
  end

  test "uses the account that the owner usually pays from" do
    allow_expecting
    bills, spending = add_account("Bills"), add_account("Spending")
    eating = owner.accounts.categories.find_by!(name: "Eating out")
    3.times { add_movement("spending", "50", account: spending, category_id: eating.id) }
    5.times { add_movement("spending", "90", account: bills) }
    dinner = {name: "Example Bistro", minor_units: 100_00, currency: "DKK", category: "Eating out"}
    use "add_expected_payments", payments: [dinner]
    assert_equal ["Spending"], answer["waiting"].pluck("account")
    # They've said something else, or it varies.
    use "add_expected_payments", payments: [dinner.merge(account: "Bills")]
    assert_equal ["Bills"], answer["waiting"].pluck("account")
    use "add_expected_payments", payments: [dinner.except(:category)]
    assert_match(/could be Bills or Spending/, result.dig("content", 0, "text"))
    2.times { add_movement("spending", "50", account: bills, category_id: eating.id) }
    use "add_expected_payments", payments: [dinner]
    assert_match(/could be Bills or Spending/, result.dig("content", 0, "text"))
    # Long ago doesn't count.
    owner.movements.where(id: Entry.where(account: bills).select(:movement_id)).update_all(date: 100.days.ago.to_date)
    use "add_expected_payments", payments: [dinner.except(:category)]
    assert_equal ["Spending"], answer["waiting"].pluck("account")
  end

  test "asks when it isn't clear where a payment comes from" do
    allow_expecting
    add_account("One")
    add_account("Two")
    good = {name: "Example", minor_units: 100, currency: "DKK", account: "One"}
    {good.except(:account) => /could be One or Two/, good.merge(currency: "GBP") => /One is in DKK/, good.merge(currency: "EUR").except(:account) => /in EUR/,
     good.merge(account: "Nowhere") => /no open account/, good.merge(category: "Nonsense") => /no spending category/, good.merge(paid_on: "2027-02-31") => /real ones/}.each do |wrong, words|
      use "add_expected_payments", payments: [good, wrong]
      assert_equal true, result["isError"], wrong.inspect
      assert_match words, result.dig("content", 0, "text")
    end
    assert_equal 0, ExpectedPayment.count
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
      assert_equal [3, ["70.00kr", "£5.00"]], [found[%w[Groceries spending]]["payments"], found[%w[Groceries spending]]["totals"].pluck("formatted")]
      assert_equal [true, 1, ["900.00kr"]], found[["Uncategorised income", "income"]].then { [it["uncategorised"], it["payments"], it["totals"].pluck("formatted")] }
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
      assert_equal ["400.00kr", "100.00kr", "300.00kr"], shop.values_at("total", "smallest", "largest").pluck("formatted")
      assert_equal [{"name" => "Uncategorised spending", "kind" => "spending", "uncategorised" => true, "payments" => 2}], shop["categories"]
    end

    use "summarise_payments", brief: true
    assert_equal [%w[name direction payments typical last_on shop_type]], answer["payees"].map(&:keys).uniq

    use "summarise_payments", limit: 1, offset: 1
    assert_equal ["Example Phones A/S", nil], [answer["payees"].sole["name"], answer["next_offset"]]
  end

  test "finds single payments, with a link to change each one" do
    fetch_payments(
      bank_payment("-100", "FOETEX City", merchant_category_code: "5411", on: 3.days.ago.to_date),
      bank_payment("-300", "FOETEX Harbour", merchant_category_code: "5411"),
      bank_payment("-50", "Example Phones A/S")
    )
    phones = owner.movements.find_by!(description: "Example Phones A/S")
    phones.update!(description: "My phone")

    [method(:use), method(:use_current)].each do |use|
      use.call "find_payments", words: "phones"
      assert_equal [1, nil], answer.values_at("payments_in_all", "next_offset")
      assert_equal({
        "payment_id" => phones.id, "name" => "Example Phones A/S", "direction" => "out", "date" => Date.current.iso8601, "account" => "Everyday",
        "amount" => {"minor_units" => 5000, "currency" => "DKK", "formatted" => "50.00kr"}, "category" => "Uncategorised spending", "kind" => "spending",
        "own_name" => nil, "own_note" => nil, "uncategorised" => true, "rule_id" => nil, "shop_type" => nil, "page" => "http://localhost:3000/money/#{phones.id}/edit"
      }, answer["payments"].sole)
    end

    use "find_payments", words: "føtex", limit: 1
    assert_equal [["FOETEX Harbour"], 2, 1], [answer["payments"].pluck("name"), *answer.values_at("payments_in_all", "next_offset")]
    use "find_payments", words: "føtex", limit: 1, offset: 1
    assert_equal [["FOETEX City"], nil], [answer["payments"].pluck("name"), answer["next_offset"]]
    assert_empty found(words: "!")

    sign_in_as_owner
    get edit_movement_path(phones)
    assert_response :success
  end

  test "everything asked for has to fit a payment" do
    @token = make_token.tap { |token| token.connected_app.update!(sees_names: true) }.plaintext_token
    everyday, pounds = add_account, add_account("Pounds 1234567", currency: "GBP")
    fun = spending("Fun")
    add_movement("spending", "100", account: everyday, description: "Cinema", category_id: fun.id)
    add_movement("income", "40", account: everyday, description: "Cinema refund", category_id: fun.id)
    add_movement("spending", "100", account: pounds, description: "Zoo", category_id: fun.id, date: 2.months.ago.to_date)
    add_movement("spending", "700", account: everyday, description: "Shoes")
    add_movement("transfer", "5", account: everyday, to_account_id: add_account("Savings").id)
    pounds.update!(closed_on: Date.current)

    {
      {category: "fun"} => ["Cinema", "Cinema refund", "Zoo"], {category: "Fun", direction: "in"} => ["Cinema refund"], {account: "pounds"} => ["Zoo"],
      {uncategorised_only: true} => ["Shoes"], {category: "uncategorised spending"} => ["Shoes"], {currency: "DKK", at_least_minor_units: 10000} => ["Cinema", "Shoes"],
      {currency: "DKK", at_least_minor_units: 4000, at_most_minor_units: 4000} => ["Cinema refund"], {from: 1.month.ago.to_date.iso8601, words: "CINE"} => ["Cinema", "Cinema refund"],
      {category: "Fun", words: "shoes"} => [], {} => ["Cinema", "Cinema refund", "Shoes", "Zoo"]
    }.each { |wanted, names| assert_equal names, found(**wanted).sort, wanted.inspect }
    assert_no_match "1234567", response.body

    {{category: "Nowhere"} => /no category called “Nowhere”/, {account: "Nowhere"} => /no account called/, {at_least_minor_units: 5} => /which currency/}.each do |wanted, words|
      use "find_payments", **wanted
      assert_equal true, result["isError"]
      assert_match words, result.dig("content", 0, "text")
    end
  end

  test "a refund is known by its shop, even if only the refund is from those days" do
    fetch_payments(bank_payment("-100", "Example Shop", merchant_category_code: "5411", on: 40.days.ago.to_date), bank_payment("30", "Example Shop"))
    from = 5.days.ago.to_date.iso8601
    assert_equal ["Example Shop"], found(from:)
    assert_equal [nil, "in"], [answer["note"], answer["payments"].sole["direction"]]
    assert_equal ["Example Shop"], found(from:, words: "example shop")
    assert_equal ["Example Shop"], found(to: 6.days.ago.to_date.iso8601)
  end

  test "finding payments can't be used to guess hidden names or numbers" do
    other = owner.accounts.create!(kind: "unseen", name: "Zelda")
    fetch_payments(bank_payment("-75", "Alex Example"), bank_payment("-20", "Sam Sample 1234 0001234567"), bank_payment("-30", "Zelda Bank A/S"))
    owner.category_rules.new(words: "zelda bank", category: other).tap { assert it.change({}) }

    answers = ["alex", "nobody"].map { |words| use("find_payments", words:).then { answer } }
    assert_equal answers.first, answers.last
    assert_equal [0, FindPaymentsTool::HIDDEN_NOTE], answers.first.values_at("payments_in_all", "note")
    assert_equal ["Zelda Bank A/S", nil, nil], found
    assert_includes answer["payments"].pluck("category"), ToolAnswers::UNSEEN_NAME
    assert_no_match(/Alex|Sam|1234567|"Zelda"/, response.body)
    use "find_payments", category: "Zelda"
    assert_match(/no category/, result.dig("content", 0, "text"))

    ConnectedApp.last.update!(sees_names: true)
    assert_equal ["Alex Example"], found(words: "alex")
    assert_nil answer["note"]
    assert_equal ["Zelda Bank A/S"], found(category: "zelda")
    assert_equal ["Sam Sample [number hidden]"], found(words: "sam")
    assert_empty found(words: "0001234567")
  end

  test "shows what changed, this month so far, new prices and each month" do
    travel_to Time.zone.local(2026, 12, 16, 12)
    @token = make_token.tap { |token| token.connected_app.update!(sees_names: true) }.plaintext_token
    everyday = add_account(opened_on: Date.new(2026, 1, 1))
    pounds = add_account("Pounds", currency: "GBP", opened_on: Date.new(2026, 12, 1))
    owner.accounts.create!(kind: "spending", name: "Trip 1234567")
    (1..12).each do |month|
      on = Date.new(2026, month, 5)
      add_movement("spending", (month < 10) ? "149" : "169", account: everyday, description: "Example Phones", category_id: spending("Bills").id, date: on)
      add_movement("spending", (month == 11) ? "300" : "100", account: everyday, description: "Example Café", category_id: spending("Eating out").id, date: on)
      add_movement("spending", "50", account: everyday, description: "Example Boats", category_id: spending("Trip 1234567").id, date: on) if month < 11
      add_movement("income", "1000", account: everyday, description: "Example Company", date: on)
    end
    add_movement("spending", "7", account: pounds, description: "Example Pub", category_id: spending("Fun").id)

    [method(:use), method(:use_current)].each do |use|
      use.call "show_trends"
      kroner, sterling = answer["currencies"]
      assert_equal ["DKK", "http://localhost:3000/trends?currency=DKK&month=2026-11"], kroner.values_at("currency", "page")
      assert_equal({"month" => "2026-12", "up_to" => "2026-12-16", "spent" => "269.00kr", "usual_by_now" => "299.00kr", "usual_by_the_end" => "299.00kr"}, formatted(kroner["this_month_so_far"]))

      changed = kroner["what_changed"]
      assert_equal ["2026-11", {"spent" => "469.00kr", "usual" => "299.00kr", "difference" => "170.00kr", "same_month_last_year" => nil}], [changed["month"], formatted(changed["altogether"])]
      eating_out = changed["more"].find { |change| change["category"] == "Eating out" }
      assert_equal ["300.00kr", "100.00kr", "200.00kr"], eating_out.values_at("spent", "usual", "difference").pluck("formatted")
      assert_equal ["Example Café", "300.00kr", "2026-11-05"], formatted(eating_out["biggest_payment"]).values_at("name", "amount", "date")
      assert_equal [["Trip [number hidden]", nil]], changed["less"].map { |change| change.values_at("category", "biggest_payment") }

      phones = owner.movements.where(description: "Example Phones").order(:date).last
      assert_equal({"name" => "Example Phones", "own_name" => nil, "category" => "Bills", "before" => "149.00kr", "now" => "169.00kr", "since" => "2026-10-05", "sure" => true, "difference_per_year" => "240.00kr", "page" => "http://localhost:3000/shops/#{phones.id}"},
        formatted(kroner["new_prices"].sole))
      assert_equal 12, kroner["months"].size
      assert_equal [{"month" => "2026-11", "whole" => true, "in" => "1,000.00kr", "out" => "469.00kr"}, {"month" => "2026-12", "whole" => false, "in" => "1,000.00kr", "out" => "269.00kr"}], kroner["months"].last(2).map { |month| formatted(month) }
      assert_equal [10000] * 10 + [30000, 10000], kroner["categories"].find { |category| category["category"] == "Eating out" }["minor_units"]
      assert_equal "1,000.00kr", kroner["average_month"]["in"]["formatted"]

      # There's nothing to compare with yet.
      assert_equal ["GBP", nil, nil, [], nil], sterling.values_at("currency", "this_month_so_far", "what_changed", "new_prices", "average_month")
      assert_nil answer["note"]
      assert_no_match "1234567", response.body
    end

    use "show_trends", currency: "EUR"
    assert_equal [[], "There's no money in or out in EUR, only in DKK and GBP."], answer.values_at("currencies", "note")

    use "show_trends", currency: "DKK", month: "2026-09"
    assert_equal ["2026-09", [], []], answer["currencies"].sole["what_changed"].values_at("month", "more", "less")
    # Too early to say what was usual, and before Tuppence knew anything.
    %w[2026-02 2020-01].each do |month|
      use("show_trends", currency: "DKK", month:)
      assert_nil answer["currencies"].sole["what_changed"], month
    end

    {"2026-12" => /isn't over/, "2027-03" => /isn't over/, "2026-13" => /written like/, "November" => /written like/}.each do |month, words|
      use("show_trends", month:)
      assert_equal true, result["isError"], month
      assert_match words, result.dig("content", 0, "text")
    end

    sign_in_as_owner
    ["/trends?currency=DKK&month=2026-11", "/shops/#{owner.movements.last.id}"].each do |page|
      get page
      assert_response :success
    end
  end

  test "trends say which months Tuppence only knows part of" do
    travel_to Time.zone.local(2026, 12, 16, 12)
    account = add_account(opened_on: Date.new(2026, 9, 25))
    (9..12).each { |month| add_movement("spending", "10", account:, date: Date.new(2026, month, (month == 9) ? 28 : 2)) }
    use "show_trends"
    assert_equal [["2026-09", false], ["2026-10", true], ["2026-11", true], ["2026-12", false]], answer["currencies"].sole["months"].map { |month| month.values_at("month", "whole") }

    account.update!(opened_on: Date.new(2026, 9, 1))
    use "show_trends"
    assert answer["currencies"].sole["months"].first["whole"]
  end

  test "trends only have the names that an app may see" do
    travel_to Time.zone.local(2026, 12, 16, 12)
    paid = (4..12).flat_map do |month|
      on = Date.new(2026, month, 5)
      [bank_payment((month < 10) ? "-149" : "-169", "Alex Example", on:), bank_payment((month < 9) ? "-20" : "-25", "Example Phones A/S", on:), bank_payment((month == 11) ? "-400" : "-90", "Sam Sample 0001234567", on:)]
    end
    fetch_payments(*paid)
    owner.movements.find_each { |movement| movement.update!(description: "My #{movement.description}") }
    owner.category_rules.new(words: "example", category: spending("Bills")).tap { assert it.change({}) }
    owner.category_rules.new(words: "sam", category: spending("Fun")).tap { assert it.change({}) }

    use "show_trends"
    kroner = answer["currencies"].sole
    assert_equal [nil, "Example Phones A/S"], kroner["new_prices"].pluck("name")
    assert_equal [nil, "400.00kr"], formatted(kroner["what_changed"]["more"].find { |change| change["category"] == "Fun" }["biggest_payment"]).values_at("name", "amount")
    assert_equal "#{ToolAnswers::HIDDEN_NOTE} #{ShowTrendsTool::NOT_COME_NOTE}", answer["note"]
    assert_no_match(/Alex|Sam|My |1234567/, response.body)

    ConnectedApp.last.update!(sees_names: true)
    use "show_trends"
    assert_equal ["Alex Example", "Example Phones A/S"], answer["currencies"].sole["new_prices"].pluck("name")
    assert_nil answer["note"]
    assert_no_match(/My |1234567/, response.body)
  end

  test "trends say which regular payments haven't come, unless their name is hidden" do
    travel_to Time.zone.local(2026, 12, 5, 12)
    fetch_payments(*(6..12).flat_map { |month| ["Alex Example", "Example Phones A/S"].map { |name| bank_payment("-149", name, on: Date.new(2026, month, 5)) } })
    account = BankAccount.last.account
    add_account("Abroad", currency: "GBP").then { |abroad| add_movement("spending", "5", account: abroad) }
    plan = Plan.start(owner, account_ids: [account.id], ends_on: Date.new(2027, 1, 29))
    travel_to Time.zone.local(2027, 1, 15, 12)
    @token = make_token.plaintext_token
    [method(:use), method(:use_current)].each do |use|
      use.call "show_trends"
      assert_equal [[], []], answer["currencies"].pluck("not_come")
    end

    BankAccount.last.update!(last_fetched_at: Time.current)
    phones = owner.movements.where(description: "Example Phones A/S").order(:date).last
    [method(:use), method(:use_current)].each do |use|
      use.call "show_trends"
      kroner, sterling = answer["currencies"]
      assert_equal [{"name" => "Example Phones A/S", "own_name" => nil, "category" => "Uncategorised spending", "every" => "month", "due_on" => "2027-01-05", "last_amount" => "149.00kr", "last_paid_on" => "2026-12-05", "page" => "http://localhost:3000/shops/#{phones.id}"}],
        kroner["not_come"].map { |some| formatted(some) }
      assert_equal [], sterling["not_come"]
      assert_includes answer["note"], "left out of not_come"
      assert_no_match "Alex", response.body
    end

    ConnectedApp.last.update!(sees_names: true)
    use "show_trends", currency: "DKK"
    assert_equal ["Alex Example", "Example Phones A/S"], answer["currencies"].sole["not_come"].pluck("name")
    assert_nil answer["note"]

    plan.lines.find_by!(name: "Example Phones A/S").update!(paid: true)
    use "show_trends", currency: "DKK"
    assert_equal ["Alex Example"], answer["currencies"].sole["not_come"].pluck("name")
  end

  test "an app can't guess what's hidden in the name of a payment that hasn't come" do
    travel_to Time.zone.local(2026, 12, 5, 12)
    fetch_payments(*(6..12).map { |month| bank_payment("-149", "Example Phones A/S", on: Date.new(2026, month, 5)) })
    account = BankAccount.last.account
    owner.movements.find_each { |movement| movement.update!(description: "Example Phones for Sam 0001234567") }
    Plan.start(owner, account_ids: [account.id], ends_on: Date.new(2027, 1, 29)).lines.destroy_all
    travel_to Time.zone.local(2027, 1, 15, 12)
    BankAccount.last.update!(last_fetched_at: Time.current)
    @token = make_token(scopes: "tuppence:read tuppence:expected tuppence:change_plans").plaintext_token
    not_come = -> { use("show_trends", currency: "DKK").then { answer["currencies"].sole["not_come"].size } }
    assert_equal 1, not_come.call

    ["Sam", "0001234567", "Phones Sam"].each do |guess|
      use "add_expected_payments", payments: [{name: guess, minor_units: 149_00, currency: "DKK"}]
      assert_equal 1, answer["waiting"].size
      assert_equal 1, not_come.call, guess
      owner.expected_payments.destroy_all
      use "change_plan", add: [{name: guess, minor_units: 149_00, currency: "DKK", due_on: "2027-01-15"}]
      answer
      assert_equal 1, not_come.call, guess
      PlanLine.destroy_all
    end

    # What it may see still counts, and so does anything the owner says.
    use "add_expected_payments", payments: [{name: "Example Phones", minor_units: 149_00, currency: "DKK"}]
    assert_equal 0, not_come.call
    owner.expected_payments.sole.update!(name: "Sam", made_by: nil, connected_app: nil)
    assert_equal 0, not_come.call
  end

  test "says which bills are ahead, and what it takes to put money aside for them" do
    travel_to Time.zone.local(2026, 12, 30, 12)
    allow_names = -> { @token = make_token.tap { |token| token.connected_app.update!(sees_names: true) }.plaintext_token }
    allow_names.call
    here = add_account("Here 1234567", opened_on: Date.new(2024, 12, 1), starting_balance: "50000")
    abroad = add_account("Abroad", currency: "GBP", opened_on: Date.new(2024, 12, 1), starting_balance: "5000")
    pay = ->(account, amount, name, *days) { days.each { |date| add_movement("spending", amount, account:, description: name, category_id: spending("Bills").id, date:) } }
    [method(:use), method(:use_current)].each do |use|
      use.call "show_bills_ahead"
      assert_equal [], answer["currencies"]
      assert_match(/doesn't know of any/, answer["note"])
    end

    pay.call(here, "1200", "Example Car Tax", Date.new(2025, 2, 3), Date.new(2026, 2, 3))
    pay.call(here, "300", "Example Water", *(1..3).map { |back| Date.new(2027, 1, 15) << 3 * back })
    pay.call(abroad, "9", "Example Storage", *(0..11).map { |back| Date.new(2026, 12, 1) << back })
    pay.call(abroad, "80", "Example Insurance", Date.new(2026, 1, 20))
    car_tax = owner.movements.where(description: "Example Car Tax").order(:date).last
    [method(:use), method(:use_current)].each do |use|
      use.call "show_bills_ahead"
      kroner, sterling = answer["currencies"]
      assert_equal ["DKK", "http://localhost:3000/bills-ahead?currency=DKK", "2,400.00kr"], formatted(kroner).values_at("currency", "page", "per_year")
      # Both of the first two are due before there have been enough paydays.
      assert_equal({"per_month" => "200.00kr", "to_start_with" => "1,300.00kr"}, formatted(kroner["putting_aside"]))
      assert_equal %w[2027-01-15 2027-02-03 2027-04-15 2027-07-15 2027-10-15], kroner["bills"].pluck("due_on")
      assert_equal({"name" => "Example Car Tax", "own_name" => nil, "category" => "Bills", "account" => "Here [number hidden]", "due_on" => "2027-02-03", "expected_amount" => "1,200.00kr", "last_amount" => "1,200.00kr", "last_paid_on" => "2026-02-03",
        "page" => "http://localhost:3000/shops/#{car_tax.id}", "every" => "year", "late" => false, "same_as" => nil}, formatted(kroner["bills"].second))
      assert_equal [["2026-12", "0.00kr"], ["2027-01", "300.00kr"], ["2027-02", "1,200.00kr"]], kroner["months"].first(3).map { |month| formatted(month).values }
      assert_equal [], kroner["maybe"]

      assert_equal ["£0.00", nil, [], []], formatted(sterling).values_at("per_year", "putting_aside", "bills", "months")
      assert_equal [["Example Insurance", "2027-01-20", "£80.00"]], sterling["maybe"].map { |bill| formatted(bill).values_at("name", "due_on", "expected_amount") }
      assert_nil answer["note"]
      assert_no_match "1234567", response.body
    end

    use "show_bills_ahead", currency: "GBP"
    assert_equal ["GBP"], answer["currencies"].pluck("currency")
    use "show_bills_ahead", currency: "EUR"
    assert_equal [[], "Tuppence doesn't know of any quarterly or yearly bills in EUR, only in DKK and GBP."], answer.values_at("currencies", "note")

    travel_to Time.zone.local(2027, 2, 5, 12)
    allow_names.call
    use "show_bills_ahead", currency: "DKK"
    assert_equal [true], answer["currencies"].sole["bills"].select { |bill| bill["name"] == "Example Car Tax" }.pluck("late")
  end

  test "bills ahead only have the names that an app may see" do
    travel_to Time.zone.local(2026, 12, 30, 12)
    days = [Date.new(2026, 5, 3), Date.new(2026, 8, 3), Date.new(2026, 11, 3)]
    fetch_payments(*days.flat_map { |on| [bank_payment("-900", "Alex Example", on:), bank_payment("-400", "Example Phones A/S", on:)] })
    owner.movements.find_each { |movement| movement.update!(description: "My #{movement.description}") }

    use "show_bills_ahead"
    kroner = answer["currencies"].sole
    assert_equal [[nil, "900.00kr"], ["Example Phones A/S", "400.00kr"]], kroner["bills"].first(2).map { |bill| formatted(bill).values_at("name", "expected_amount") }
    assert_equal "5,200.00kr", kroner["per_year"]["formatted"]
    assert_equal ToolAnswers::HIDDEN_NOTE, answer["note"]
    assert_no_match(/Alex|My /, response.body)

    ConnectedApp.last.update!(sees_names: true)
    use "show_bills_ahead"
    assert_equal ["Alex Example", "Example Phones A/S"], answer["currencies"].sole["bills"].first(2).pluck("name")
    assert_nil answer["note"]
  end

  test "an app can't guess a hidden name from which bills are ahead" do
    travel_to Time.zone.local(2026, 12, 30, 12)
    fetch_payments(*[4, 7, 10].map { |month| Date.new(2026, month, 5) }.map { |on| bank_payment("-900", "Alex Example", on:) }, bank_payment("-900", "Example Shop"))
    @token = make_token(scopes: "tuppence:read tuppence:expected").plaintext_token
    due = -> { use("show_bills_ahead").then { answer["currencies"].sole["bills"].first["due_on"] } }
    assert_equal "2027-01-05", due.call

    # It says that another payment was the one it made up.
    use "add_expected_payments", payments: [{name: "Alex", minor_units: 900_00, currency: "DKK"}]
    expected = owner.expected_payments.sole
    expected.update!(movement: owner.movements.find_by!(description: "Example Shop"), ticked_at: Time.current) if expected.waiting?
    assert_equal "2027-01-05", due.call
    expected.reload.update!(made_by: nil, connected_app: nil)
    assert_equal "2027-04-05", due.call
  end

  test "people's names are only shown to apps that may see them, and account numbers never are" do
    fetch_payments(bank_payment("-75", "Alex Example"), bank_payment("-20", "Sam Sample 1234 0001234567"))

    use "summarise_payments"
    assert_equal [nil, nil], answer["payees"].pluck("name")
    assert_equal 2, answer["hidden_names"]
    assert_includes answer["note"], "AI apps"
    assert_no_match(/Alex|Sam|1234567/, response.body)

    ConnectedApp.last.update!(sees_names: true)
    use "summarise_payments"
    assert_equal ["Alex Example", "Sam Sample [number hidden]"], answer["payees"].pluck("name").sort
    assert_no_match "1234567", response.body
  end

  test "the tools for rules need the owner's permission" do
    rule = add_rule("example", "Groceries")
    {"list_rules" => {}, "preview_rules" => {rules: [{words: "shop", category: "Fun"}]}, "add_rules" => {rules: [{words: "shop", category: "Fun"}]},
     "change_rules" => {changes: [{id: rule.id, category: "Fun"}]}, "remove_rules" => {ids: [rule.id]}}.each do |tool, arguments|
      use tool, **arguments
      assert_equal true, result["isError"], tool
      assert_match(/box about rules/, result.dig("content", 0, "text"))
    end
    assert_equal [rule], owner.category_rules.to_a
    assert_equal 0, RuleChange.count
  end

  test "says to try again if something else is writing to the database" do
    allow_rules
    replace_method(RuleChange, :preview, ->(*, **) { raise ActiveRecord::StatementTimeout, "database is locked" }) do
      use("preview_rules", rules: [{words: "shop", category: "Fun"}])
    end
    assert_equal true, result["isError"]
    assert_match(/Try again in a moment/, result.dig("content", 0, "text"))

    @token = make_token(scopes: "tuppence:read tuppence:buckets").plaintext_token
    replace_method(BucketChange, :make, ->(*, **) { raise ActiveRecord::StatementTimeout, "database is locked" }) do
      use("change_buckets", add: [{name: "Holiday"}])
    end
    assert_match(/Try again in a moment/, result.dig("content", 0, "text"))
  end

  test "trying out rules shows what they'd sort, and changes nothing" do
    allow_rules
    fetch_payments(bank_payment("-100", "Example Shop A/S"), bank_payment("-40", "Example Shop A/S"), bank_payment("-20", "Example Shoppers"), bank_payment("-5", "Alex Example"))
    rules = [{words: "example shop", category: "groceries"}, {words: "Example Shop A/S", category: "Fun", at_least_minor_units: 50_00, currency: "DKK"}, {words: "nowhere", category: "Salary"}]

    [method(:use), method(:use_current)].each do |use|
      use.call("preview_rules", rules:)
      groceries, fun, nowhere = answer["rules"]
      # The longer words win, and payments whose names are hidden aren't mentioned.
      assert_equal [["Groceries", 1], ["Fun", 1], ["Salary", 0]], [groceries, fun, nowhere].map { it.values_at("category", "payments") }
      assert_equal ["Example Shop A/S"], groceries["names"].pluck("name")
      assert_equal "50.00kr", fun.dig("at_least", "formatted")
      assert_equal 2, answer["payments_in_all"]
      assert_match(/aren't counted/, answer["note"])
      assert_no_match "Shoppers", response.body
    end
    assert_equal [0, 0], [CategoryRule.count, RuleChange.count]
    assert_equal 4, Movement.waiting_for_rules(owner).count
  end

  test "rules sort money both ways unless an app says not to, and can need whole words" do
    allow_rules
    fetch_payments(bank_payment("-100", "Example Bar A/S"), bank_payment("40", "Example Bar A/S"), bank_payment("-20", "Example Barber A/S"))
    rules = [{words: "example bar", category: "Fun", whole_words: true}]
    use("preview_rules", rules:)
    bar = answer["rules"].sole
    assert_equal [true, true, 2], bar.values_at("money_in_too", "whole_words", "payments")
    assert_equal %w[in out], bar["names"].pluck("direction").sort

    use "preview_rules", rules: [{words: "example bar", category: "Fun", money_in_too: false}]
    assert_equal [false, false, 2], answer["rules"].sole.values_at("money_in_too", "whole_words", "payments")
    assert_equal %w[out], answer["rules"].sole["names"].pluck("direction").uniq

    use("add_rules", rules:)
    rule = owner.category_rules.sole
    use "remove_rules", ids: [rule.id]
    assert_equal 1, RuleChange.newest_first.first.undo
    assert_equal [true, true], owner.category_rules.sole.values_at(:money_in_too, :whole_words)
  end

  test "rules can be for a type of shop" do
    allow_rules
    fetch_payments(bank_payment("-100", "Example Bistro", merchant_category_code: "5812"), bank_payment("-40", "No Such Bar", merchant_category_code: "5813"),
      bank_payment("-20", "Zettle *Zelda Sample", merchant_category_code: "5814"))
    use "summarise_payments"
    assert_equal ["eating_out"], answer["payees"].pluck("shop_type").uniq

    rules = [{shop_type: "eating_out", category: "Eating out"}, {words: "example", category: "Fun"}]
    [method(:use), method(:use_current)].each do |use|
      use.call("preview_rules", rules:)
      assert_equal [[nil, "eating_out", 1], ["example", nil, 1]], answer["rules"].map { it.values_at("words", "shop_type", "payments") }
      assert_no_match "Zelda", response.body
    end
    use("add_rules", rules:)
    id = answer["rules"].first["id"]
    assert_equal 2, CategoryRule.find(id).movements.count
    use "list_rules"
    assert_equal ["eating_out", nil], answer["rules"].pluck("shop_type")

    {{category: "Fun"} => /words can't be blank/, {shop_type: "eating_out", category: "Home"} => /restaurants, cafés and bars: it already has a rule/,
     {shop_type: "bakeries", category: "Salary"} => /money out/, {shop_type: "bakeries", words: "bread", category: "Home"} => /can't be in a rule for a type/}.each do |bad, why|
      use "add_rules", rules: [bad]
      assert_match why, result.dig("content", 0, "text")
    end

    use "remove_rules", ids: [id]
    assert_equal ["restaurants, cafés and bars"], answer["removed"]
    assert_equal 1, owner.rule_changes.last.undo
    assert_equal "eating_out", CategoryRule.find(id).shop_type
  end

  test "rules can't be used to guess hidden names or numbers" do
    allow_rules
    fetch_payments(bank_payment("-75", "Zelda Example"), bank_payment("-20", "Example Phones 0001234567 A/S"))
    guesses = [{words: "ze", category: "Fun"}, {words: "example phones", category: "Bills"}, {words: "example phones 0001", category: "Home"}]
    use "preview_rules", rules: guesses
    assert_equal [0, 1, 0], answer["rules"].pluck("payments")
    use "add_rules", rules: guesses
    assert_equal [0, 1, 0], answer["rules"].pluck("payments")
    use "list_rules"
    assert_equal [0, 1, 0], answer["rules"].pluck("payments")
    # They still sort everything they fit.
    assert_equal [1, 0, 1], owner.category_rules.order(:id).map { it.movements.count }

    ConnectedApp.last.update!(sees_names: true)
    use "list_rules"
    assert_equal [1, 1, 0], answer["rules"].pluck("payments")
    assert_nil answer["note"]
  end

  test "adding rules, listing them and removing them" do
    allow_rules
    fetch_payments(bank_payment("-100", "Example Shop A/S"), bank_payment("-20", "Example Trains A/S"))
    theirs = add_rule("example trains", "Transport")

    use "add_rules", rules: [{words: "example", category: "Groceries"}]
    added = answer["rules"].sole
    assert_equal [1, 1], [added["payments"], answer["payments_in_all"]]

    use_current "list_rules"
    assert_equal [["example trains", nil, 1], ["example", "Claude", 1]], answer["rules"].map { it.values_at("words", "added_by", "payments") }

    use "remove_rules", ids: [theirs.id, added["id"], added["id"]]
    assert_equal ["example trains", "example"], answer["removed"]
    assert_equal [0, 2], [CategoryRule.count, Movement.waiting_for_rules(owner).count]
    assert_equal %w[added removed], RuleChange.order(:id).pluck(:kind)
  end

  test "rules with a problem change nothing, and say why" do
    allow_rules
    # Otherwise, it isn't told which rule is in the way.
    ConnectedApp.last.update!(sees_names: true)
    taken = add_rule("taken", "Groceries")
    owner.accounts.create!(kind: "income", name: "Fun")
    good = {words: "example", category: "Groceries"}
    {
      {words: "shop", category: "Yachts"} => /no category called “Yachts”/,
      {words: "shop", category: "Uncategorised spending"} => /no category/,
      {words: "shop", category: "Fun"} => /say which kind/,
      {words: "x", category: "Home"} => /two letters/,
      {words: "TAKEN", category: "Home"} => /already has a rule, with the id #{taken.id}, which puts it in Groceries, but only money out\. You can change that one/,
      {words: "Example", category: "Home"} => /two of the rules you sent would be the same/,
      {words: "shop", category: "Home", at_least_minor_units: 5} => /currency needs choosing/,
      {words: "shop", category: "Home", at_least_minor_units: 5, at_most_minor_units: 4, currency: "DKK"} => /at least as much/
    }.each do |bad, why|
      %w[preview_rules add_rules].each do |tool|
        use tool, rules: [good, bad]
        assert_equal true, result["isError"], bad
        assert_match why, result.dig("content", 0, "text")
      end
    end
    use "remove_rules", ids: [CategoryRule.last.id, 0]
    assert_match(/no rule with the id 0/, result.dig("content", 0, "text"))
    assert_equal [1, 0], [CategoryRule.count, RuleChange.count]

    use "add_rules", rules: [{words: "shop", category: "Fun", kind: "income"}]
    assert_equal "income", answer["rules"].sole["kind"]
  end

  test "accounts that Tuppence can't see keep their names, and apps need permission to add rules for them" do
    allow_rules
    other = owner.accounts.create!(kind: "unseen", name: "Zelda")
    fetch_payments(bank_payment("-100", "Zelda Bank A/S"))
    rule = owner.category_rules.new(words: "zelda bank", category: other).tap { assert it.change({}) }

    [["summarise_payments", -> { answer["payees"].sole["categories"].sole.values_at("name", "kind") }], ["list_rules", -> { answer["rules"].sole.values_at("category", "kind") }]].each do |tool, shown|
      ConnectedApp.last.update!(sees_names: false)
      use tool
      assert_equal [ToolAnswers::UNSEEN_NAME, "unseen"], shown.call
      ConnectedApp.last.update!(sees_names: true)
      use tool
      assert_equal ["Zelda", "unseen"], shown.call
    end

    use "add_rules", rules: [{words: "shop", category: "Zelda"}]
    assert_match(/no category called “Zelda”/, result.dig("content", 0, "text"))
    use "add_rules", rules: [{words: "shop", unseen_account_id: other.id}]
    assert_match(/leave the box about moving money between accounts ticked/, result.dig("content", 0, "text"))
    use "list_categories"
    assert_no_match(/zelda/i, response.body)

    use "list_rules"
    assert_equal "zelda bank", answer["rules"].sole["words"]
    ConnectedApp.last.update!(sees_names: false)
    use "list_rules"
    assert_equal RuleTools::HIDDEN_WORDS, answer["rules"].sole["words"]
    assert_no_match(/zelda/i, response.body)
    use "remove_rules", ids: [rule.id]
    assert_equal [RuleTools::HIDDEN_WORDS], answer["removed"]
    assert_no_match(/zelda/i, response.body)
  end

  test "an app can't touch someone else's rules" do
    allow_rules
    stranger = User.create!(passkey_handle: "someone-else")
    rule = stranger.category_rules.create!(words: "example", category: stranger.accounts.categories.find_by!(name: "Fun"))
    use "remove_rules", ids: [rule.id]
    assert_equal true, result["isError"]
    use "list_rules"
    assert_empty answer["rules"]
    assert CategoryRule.exists?(rule.id)
  end

  test "says which rule sorted a payment, unless that gives away what's hidden" do
    allow_rules
    fetch_payments(bank_payment("-10", "Example Shop A/S"), bank_payment("-20", "Zelda Example"), bank_payment("-30", "Example Phones 0001234567 A/S"), bank_payment("-40", "No Such Trains A/S"))
    shop, zelda, phones = add_rule("example shop", "Groceries"), add_rule("zelda", "Fun"), add_rule("example phones 0001", "Home")
    rules = -> { answer["payments"].sort_by { it["amount"]["minor_units"] }.pluck("rule_id") }
    [method(:use), method(:use_current)].each do |use|
      use.call "find_payments"
      assert_equal [shop.id, nil, nil, nil], rules.call
    end
    ConnectedApp.last.update!(sees_names: true)
    use "find_payments"
    assert_equal [shop.id, zelda.id, nil, nil], rules.call
    assert_equal 1, phones.movements.count
  end

  test "changing rules can be tried first, and undone in one go" do
    allow_rules
    fetch_payments(bank_payment("-100", "Example Shop A/S"), bank_payment("30", "Example Shop A/S"), bank_payment("-20", "Example Trains A/S"), bank_payment("-5", "No Such Cafe A/S"))
    shop, trains = add_rule("example shop", "Groceries"), add_rule("example trains", "Fun")
    shop.change(at_least_minor_units: 1, currency: "DKK")
    changes = [{id: shop.id, money_in_too: true, at_least_minor_units: nil}, {id: trains.id, words: "station", category: "Transport"}]
    before = rules_now

    [method(:use), method(:use_current)].each do |use|
      use.call "preview_rules", changes:, rules: [{words: "no such", category: "Eating out"}]
      assert_equal [[nil, "no such", 1, 0], [shop.id, "example shop", 1, 0], [trains.id, "station", 0, 1]], answer["rules"].map { it.values_at("id", "words", "gains", "loses") }
      assert_equal [nil, 2], answer["rules"].second.values_at("at_least", "payments")
    end
    assert_equal [before, 0], [rules_now, RuleChange.count]

    use("change_rules", changes:)
    assert_equal [[shop.id, 2], [trains.id, 0]], answer["rules"].map { it.values_at("id", "payments") }
    use "list_rules"
    assert_equal ["Claude"], answer["rules"].pluck("added_by").uniq

    sign_in_as_owner
    get rules_url
    assert_select "#changes"
    assert_select "strong", "Claude changed 2 rules"
    assert_select ".klods-details--plain", /“example trains” in.*Fun.* → “station” in.*Transport/
    delete rule_change_url(RuleChange.sole)
    assert_equal "Undone. I've put 2 rules back how they were.", flash[:notice]
    assert_equal before, rules_now
    assert_ledger_balances
  end

  test "changes to rules with a problem change nothing, and say why" do
    allow_rules
    # Otherwise, it isn't told which rule is in the way.
    ConnectedApp.last.update!(sees_names: true)
    shop, trains = add_rule("shop", "Groceries"), add_rule("trains", "Transport")
    good = {id: trains.id, category: "Travel"}
    before = rules_now
    {
      [good, {id: shop.id, category: "Yachts"}] => /no category called “Yachts”/,
      [good, {id: shop.id, words: "Shop"}, {id: 0, words: "a b"}] => /no rule with the id 0/,
      [good, good] => /only be changed once/,
      [good, {id: shop.id, category: "groceries"}] => /like that already/,
      [good, {id: shop.id, at_least_minor_units: 5}] => /currency needs choosing/,
      [good, {id: shop.id, category: "Fun", unseen_account_id: 1}] => /not both/,
      [{id: shop.id, words: "trains"}] => /already has a rule, with the id #{trains.id}/
    }.each do |changes, why|
      %w[preview_rules change_rules].each do |tool|
        use(tool, changes:)
        assert_match why, result.dig("content", 0, "text")
      end
    end
    use "preview_rules"
    assert_match(/nothing to try/, result.dig("content", 0, "text"))
    assert_equal [before, 0], [rules_now, RuleChange.count]
  end

  test "changing a rule can't show the words that are hidden from an app" do
    allow_rules
    other = owner.accounts.create!(kind: "unseen", name: "Zelda")
    rule = owner.category_rules.new(words: "zelda bank", category: other).tap { assert it.change({}) }
    %w[preview_rules change_rules].each do |tool|
      use tool, changes: [{id: rule.id, category: "Fun"}]
      assert_match(/words are hidden from you/, result.dig("content", 0, "text"))
      assert_no_match(/zelda/i, response.body)
    end
    # It's the same answer for a rule that isn't hidden, so it doesn't say that this was a good guess.
    add_rule("trains", "Transport")
    refusals = ["zelda bank", "trains"].map do |words|
      use "add_rules", rules: [{words:, category: "Transport"}]
      result.dig("content", 0, "text").sub(words, "")
    end
    assert_match(/already has a rule\. Look for it with list_rules/, refusals.first)
    assert_equal 1, refusals.uniq.size
    use "list_rules", words: "zelda"
    assert_empty answer["rules"]

    ConnectedApp.last.update!(sees_names: true)
    use "list_rules", words: "zelda"
    assert_equal [rule.id], answer["rules"].pluck("id")
    use "change_rules", changes: [{id: rule.id, category: "Fun"}]
    assert_equal "Fun", rule.reload.category.name
  end

  test "a long list of rules can be searched, and comes in parts" do
    allow_rules
    shop, bistro, type = add_rule("example shop", "Groceries"), add_rule("example bistro", "Eating out"), owner.category_rules.new(shop_type: "eating_out", category: spending("Eating out")).tap { it.change({}) }
    {{words: "føtex"} => [], {words: "EXAMPLE"} => [shop, bistro], {words: "restaurants"} => [type], {category: "eating"} => [bistro, type], {category: "Eating out", words: "bistro"} => [bistro], {ids: [shop.id, 0]} => [shop]}.each do |wanted, rules|
      use "list_rules", **wanted
      assert_equal [rules.map(&:id), rules.size], [answer["rules"].pluck("id"), answer["rules_in_all"]], wanted
    end
    use "list_rules", limit: 2
    assert_equal [2, 3, 2], [answer["rules"].size, *answer.values_at("rules_in_all", "next_offset")]
    use_current "list_rules", limit: 2, offset: 2
    assert_equal [[type.id], nil], [answer["rules"].pluck("id"), answer["next_offset"]]
    use "list_rules", category: "Yachts"
    assert_match(/no category called “Yachts”/, result.dig("content", 0, "text"))
  end

  test "only shows an app its own owner's money" do
    stranger = User.create!(passkey_handle: "someone-else")
    add_movement("spending", "5", account: add_account(user: stranger), user: stranger)

    use "summarise_payments"
    assert_empty answer["payees"]
    use "find_payments"
    assert_empty answer["payments"]
    use "show_trends"
    assert_equal [[], "There's no money in or out here yet."], answer.values_at("currencies", "note")
    use "list_categories"
    assert_equal 0, answer["categories"].sum { |category| category["payments"] }
  end

  test "explains dates it can't read" do
    %w[list_categories summarise_payments find_payments].each do |tool|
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
    ask "tools/call", {name: "safe_to_spend", arguments: {colour: "green"}}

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
    SafeToSpend.define_singleton_method(:new) { |*| raise "secret details" }

    ask "tools/call", {name: "safe_to_spend", arguments: {}}

    assert_no_match "secret details", response.body
    assert_match "MCP error: RuntimeError", log.string
    assert_no_match "secret details", log.string
  ensure
    SafeToSpend.singleton_class.remove_method(:new)
    Rails.logger.stop_broadcasting_to(logger)
  end

  private

  def use(tool, **arguments) = ask("tools/call", {name: tool, arguments:})

  def use_current(tool, **arguments) = ask_current("tools/call", {name: tool, arguments:}, "Mcp-Name" => tool)

  def allow_plans = @token = make_token(scopes: "tuppence:read tuppence:plans").plaintext_token

  def allow_changing_plans(also: nil) = @token = make_token(scopes: ["tuppence:read tuppence:change_plans", also].compact.join(" ")).plaintext_token

  def allow_expecting = @token = make_token(scopes: "tuppence:read tuppence:expected").plaintext_token

  def allow_rules = @token = make_token(scopes: "tuppence:read tuppence:rules").plaintext_token

  def dkk(minor_units) = Money.new(minor_units:, currency: "DKK")

  def start_empty_plan
    account = add_account("Everyday 1234567", starting_balance: "10000")
    plan = Plan.start(owner, account_ids: [account.id], ends_on: 20.days.from_now.to_date)
    plan.lines.destroy_all
    [plan.reload, account]
  end

  def rules_now = [CategoryRule.order(:id).map { it.attributes.except("updated_at") }, owner.movements.order(:id).pluck(:id, :category_rule_id)]

  def spending(name) = owner.accounts.categories.find_by!(kind: "spending", name:)

  def add_rule(words, category)
    owner.category_rules.new(words:, category: owner.accounts.categories.find_by!(name: category)).tap { assert it.change({}) }
  end

  # With each amount as it's shown.
  def formatted(thing) = thing.transform_values { |value| value.is_a?(Hash) ? value["formatted"] : value }

  # The names of the payments that fit.
  def found(**wanted)
    use "find_payments", **wanted
    answer["payments"].pluck("name")
  end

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
