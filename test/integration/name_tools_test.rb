require "test_helper"

# What AI apps can do with the owner's own names for payments, and how the owner undoes it.
class NameToolsTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include BankHelpers

  setup do
    travel_to Date.new(2026, 12, 30).noon
    sign_in_as_owner
    @account = add_account(opened_on: Date.new(2024, 12, 1))
    allow "names", sees_names: true
  end

  test "an app needs the owner's permission, and to see everyone's names" do
    payment = add "90", "Online Payment A/S"
    naming = {payments: [{payment_id: payment.id, name: "Example Cloud"}]}
    allow "sorting", sees_names: true
    assert_match(/box about their own names/, refusal("name_payments", **naming))
    allow "names"
    assert_match(/Show names/, refusal("name_payments", **naming))
    assert_equal ["Online Payment A/S", 0], [payment.reload.name, NameChange.count]
  end

  test "an app only sees the owner's names, and finds payments by them, with permission" do
    payment = add "90", "Online Payment A/S"
    payment.give_own_name("Dinner with Sam 0001234567")
    allow "sorting", sees_names: true
    use "find_payments"
    assert_equal ["Online Payment A/S", nil], answer["payments"].sole.values_at("name", "own_name")
    use "find_payments", words: "dinner"
    assert_empty answer["payments"]

    allow "names"
    use "find_payments", words: "dinner"
    assert_equal ["Online Payment A/S", "Dinner with Sam [number hidden]"], answer["payments"].sole.values_at("name", "own_name")
    assert_no_match "1234567", response.body
  end

  test "an app never sees the owner's notes, or finds payments by them" do
    payment = add "90", "Online Payment A/S"
    payment.update!(note: "Dinner with Sam")
    use "find_payments", words: "dinner"
    assert_empty answer["payments"]
    use "find_payments"
    assert_equal [payment.id], answer["payments"].map { |found| found["payment_id"] }
    assert_no_match(/dinner/i, response.body)

    allow "expected", sees_names: true
    owner.expected_payments.create!(name: "Harbour Café", amount: "50", account: @account, paid_on: Date.current, note: "Dinner with Sam")
    arrived = owner.expected_payments.create!(name: "Online Payment", amount: "90", account: @account, paid_on: Date.current, note: "Dinner with Sam")
    assert arrived.tick_off(payment)
    use "list_expected_payments"
    assert_equal [1, 1], answer.values_at("waiting", "arrived").map(&:size)
    assert_no_match(/dinner/i, response.body)
  end

  test "payments it names become a bill ahead, and the owner can undo it" do
    payments = [Date.new(2025, 3, 12), Date.new(2026, 3, 11)].map { |on| add "90", on: }
    [[Date.new(2025, 6, 1), "300"], [Date.new(2025, 9, 20), "12"], [Date.new(2026, 7, 7), "45"]].each { |on, amount| add amount, on: }
    use "show_bills_ahead"
    assert_empty answer["currencies"]

    use "name_payments", payments: payments.map { |payment| {payment_id: payment.id, name: " Example  Cloud "} }
    assert_equal [[nil, "Example Cloud", true]] * 2, answer["payments"].map { |payment| payment.values_at("own_name_before", "own_name", "changed") }
    assert_equal 2, answer["changes_in_all"]
    use "show_bills_ahead"
    assert_equal ["Online Payment", "Example Cloud", "2027-03-11"], answer["currencies"].sole["bills"].sole.values_at("name", "own_name", "due_on")
    allow "sorting", sees_names: true
    use "show_bills_ahead"
    assert_nil answer["currencies"].sole["bills"].sole["own_name"]
    assert_no_match "Example Cloud", response.body

    get movements_url
    assert_select "#changes", "What AI apps have named"
    assert_select "strong", "Claude named 2 payments"
    assert_select "small", "No name → Example Cloud"
    delete name_change_url(NameChange.sole)
    assert_match(/put back 2 names/, flash[:notice])
    assert_equal ["Online Payment"], payments.map { |payment| payment.reload.name }.uniq
    get movements_url
    assert_select "form[action=?]", name_change_path(NameChange.sole), 0
    assert_ledger_balances
  end

  test "undoing a name also undoes that it ticked off an expected payment" do
    fun = owner.accounts.categories.find_by!(name: "Fun")
    expected = owner.expected_payments.create!(name: "Example Cloud", amount: "90", account: @account, paid_on: Date.current, category: fun)
    travel 1.minute
    payment = add "90"
    ExpectedPaymentFinder.new(owner).call
    assert_predicate expected.reload, :waiting?
    naming = {payments: [{payment_id: payment.id, name: "Example Cloud"}]}
    use "name_payments", **naming
    assert_equal [payment.id, fun], [expected.reload.movement_id, payment.reload.category]
    delete name_change_url(NameChange.last)
    assert_predicate expected.reload, :waiting?
    assert_equal [nil, true], [payment.reload.own_name, payment.category.uncategorised?]
    assert_ledger_balances

    # It can still be that one, and if the owner says so themselves, it stays.
    use "name_payments", **naming
    assert_equal payment.id, expected.reload.movement_id
    expected.untick(for_good: false)
    travel 1.minute
    assert expected.tick_off(payment.reload)
    delete name_change_url(NameChange.last)
    assert_equal [payment.id, nil], [expected.reload.movement_id, payment.reload.own_name]
  end

  test "a bill that an app said was paid has come, if the app may see what the owner calls it" do
    travel_to Date.new(2027, 1, 15).noon
    (1..4).each { |back| add("149", on: Date.new(2027, 1, 5) << back).give_own_name("Example Cloud") }
    # Otherwise I wouldn't know that there have been payments since.
    add "7", "Example Shop"
    owner.expected_payments.create!(name: "Example Cloud", amount: "149", account: @account, paid_on: Date.current, made_by: "Claude")
    {"names" => 0, "sorting" => 1}.each do |scope, count|
      allow scope, sees_names: true
      assert_equal count, MissedBills.new(owner, app: ConnectedApp.last).all.size, scope
    end
  end

  test "a bill ahead that an app said was paid is the next one, if the app may see what the owner calls it" do
    [Date.new(2025, 1, 12), Date.new(2026, 1, 11)].each { |on| add("90", on:).give_own_name("Example Cloud") }
    other = add_account("Other")
    paid = add_movement("spending", "90", account: other, description: "Card 4411")
    owner.expected_payments.create!(name: "Example Cloud", amount: "90", account: other, paid_on: Date.current, made_by: "Claude", movement: paid, ticked_at: Time.current)
    {"names" => 2028, "sorting" => 2027}.each do |scope, year|
      allow scope, sees_names: true
      assert_equal year, BillsAhead.new(owner, app: ConnectedApp.last).all.sole.due_on.year, scope
    end
  end

  test "undoing leaves alone what has changed since, and works in any order" do
    one, two = add("10"), add("20")
    use "name_payments", payments: [{payment_id: one.id, name: "Tea"}, {payment_id: two.id, name: "Wool"}]
    use "name_payments", payments: [{payment_id: one.id, name: ""}]
    assert_equal ["Tea", nil, true], answer["payments"].sole.values_at("own_name_before", "own_name", "changed")
    first, second = NameChange.order(:id).to_a
    get movements_url
    assert_select "strong", "Claude took the names from 1 payment"

    delete name_change_url(first)
    assert_match(/put back 1 name\. 1 name changed since then, so I left it alone/, flash[:notice])
    assert_equal [nil, nil], [one, two].map { |payment| payment.reload.own_name }
    assert_equal 1, second.undo
    assert_equal "Tea", one.reload.own_name
    assert_equal 1, NameChange.find(first.id).undo
    assert_nil one.reload.own_name
    delete name_change_url(second)
    assert_match(/can't undo that/, flash[:alert])

    use "name_payments", payments: [{payment_id: one.id, name: "Cake"}]
    one.reload.destroy!
    get movements_url
    assert_select "main", /A payment that isn't here any more/
    assert_not_predicate NameChange.last, :undoable?
  end

  test "it does all of them or none, and only for what a bank has named" do
    payment = add "10"
    typed = add_movement("spending", "5", account: @account, description: "Tea")
    {typed.id => /isn't here any more|can have a name/, 999_999 => /no payment with the id 999999/}.each do |id, words|
      assert_match words, refusal("name_payments", payments: [{payment_id: payment.id, name: "Cake"}, {payment_id: id, name: "Cake"}])
    end
    assert_match(/only be there once/, refusal("name_payments", payments: [{payment_id: payment.id, name: "Cake"}, {payment_id: payment.id, name: "Tea"}]))
    assert_equal ["Online Payment", "Tea", 0], [payment.reload.name, typed.reload.name, NameChange.count]

    # Nothing to do isn't a change.
    use "name_payments", payments: [{payment_id: payment.id, name: ""}]
    assert_equal [0, 0], [answer["changes_in_all"], NameChange.count]
  end

  test "the bank's own name in other letters isn't a change" do
    payment = add "10", "EXAMPLE FILMS"
    use "name_payments", payments: [{payment_id: payment.id, name: "Example Films"}]
    assert_equal [nil, false, 0], [*answer["payments"].sole.values_at("own_name", "changed"), answer["changes_in_all"]]
    assert_equal ["EXAMPLE FILMS", 0], [payment.reload.description, NameChange.count]
  end

  test "an app can't guess the owner's names with a plan or an expected payment" do
    plan = Plan.start(owner, account_ids: [@account.id], ends_on: 20.days.from_now.to_date)
    plan.lines.destroy_all
    {%w[change_plans expected] => false, %w[change_plans expected names] => true}.each do |scopes, seen|
      allow(*scopes, sees_names: true)
      use "change_plan", add: [{name: "Dinner with Sam", minor_units: 90_00, currency: "DKK"}]
      use "add_expected_payments", payments: [{name: "Supper with Alex", minor_units: 300_00, currency: "DKK", paid_on: Date.current.iso8601}]
      travel 1.minute
      dinner, supper = add("90"), add("300")
      dinner.give_own_name("Dinner with Sam")
      supper.give_own_name("Supper with Alex")
      ExpectedPaymentFinder.new(owner).call
      use "show_plan"
      assert_equal [seen], answer["items"].select { |item| item["name"] == "Dinner with Sam" }.pluck("done")
      assert_equal seen, ExpectedPayment.last.movement_id.present?
      ExpectedPayment.delete_all
      PlanLine.delete_all
      [dinner, supper].each { |payment| payment.reload.destroy! }
    end
  end

  test "the AI apps page says what an app can do with names" do
    get connect_url
    assert_select "li", "Can see your own names for payments, and add and change them"
    ConnectedApp.last.update!(sees_names: false)
    get connect_url
    assert_select "li", /but not add any unless it sees everyone's names/
  end

  private

  def allow(*scopes, sees_names: false)
    token = make_token(scopes: ["tuppence:read", *scopes.map { "tuppence:#{it}" }].join(" "))
    token.connected_app.update!(sees_names:)
    @token = token.plaintext_token
  end

  # Something that a bank says was paid.
  def add(amount, name = "Online Payment", on: Date.current)
    add_movement("spending", amount, account: @account, description: name, date: on).tap do |movement|
      @account.bank_transactions.create!(source: "example", date: on, minor_units: -Integer(amount) * 100, details: bank_payment("-#{amount}", name, on:), movement:)
    end
  end

  def use(tool, **arguments)
    post "/mcp", params: {jsonrpc: "2.0", id: 1, method: "tools/call", params: {name: tool, arguments:}}.to_json,
      headers: {"Content-Type" => "application/json", "Accept" => "application/json, text/event-stream", "MCP-Protocol-Version" => "2025-11-25", "Authorization" => "Bearer #{@token}"}
  end

  def refusal(tool, **arguments)
    use(tool, **arguments)
    assert_equal true, response.parsed_body.dig("result", "isError"), response.body
    response.parsed_body.dig("result", "content", 0, "text")
  end

  def answer
    result = response.parsed_body["result"]
    assert_equal false, result["isError"], result["content"].to_s
    result["structuredContent"]
  end
end
