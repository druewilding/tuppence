require "test_helper"

# What AI apps can do with single payments and transfers, and how the owner undoes it.
class SortingToolsTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include BankHelpers

  setup do
    sign_in_as_owner
    @account = add_account
    allow "sorting"
  end

  test "sorting and transfers each need the owner's permission" do
    payment = add_movement("spending", "10", account: @account)
    sorting = {payments: [{payment_id: payment.id, category: "Fun"}]}
    transfers = {answers: [{suggestion_id: "x", transfer: true}]}
    allow "rules"
    {"preview_sorting" => sorting, "sort_payments" => sorting}.each { |tool, arguments| assert_match(/box about single payments/, refusal(tool, **arguments)) }
    {"list_transfers" => {}, "preview_transfers" => transfers, "answer_transfers" => transfers}.each { |tool, arguments| assert_match(/box about moving money/, refusal(tool, **arguments)) }
    assert_predicate payment.reload.category, :uncategorised?
    assert_equal [0, 0], [SortingChange.count, TransferChange.count]
  end

  test "trying it out changes nothing, and sorting can be undone" do
    add_rule("trains", "Transport")
    new, ruled, mine, refund = add("10"), add("20", "Example Trains"), add("30", "Example Hat", category: "Shopping"), add("5", kind: "income")
    payments = [{payment_id: new.id, category: "fun"}, {payment_id: ruled.id, category: "Travel"}, {payment_id: mine.id, category: "Fun"}, {payment_id: refund.id, category: "Fun"}]
    before = state(new, ruled, mine, refund)

    use "preview_sorting", payments: payments
    assert_equal [["Uncategorised", "nobody", "Fun"], ["Transport", "rule", "Travel"], ["Shopping", "owner", "Fun"]], answer["payments"].first(3).map { it.values_at("category_before", "sorted_before_by", "category_after") }
      .map { |from, *rest| [(from == new.category.name) ? "Uncategorised" : from, *rest] }
    assert_equal [false, false, false, true], answer["payments"].pluck("refund")
    assert_equal 4, answer["changes_in_all"]
    assert_equal before, state(new, ruled, mine, refund)
    assert_equal 0, SortingChange.count

    use "sort_payments", payments: payments
    assert_equal 4, answer["changes_in_all"]
    assert_equal %w[Fun Travel Fun Fun], [new, ruled, mine, refund].map { it.reload.category.name }
    # Rules leave them alone now.
    CategorySorter.new(owner).call
    assert_equal "Travel", ruled.reload.category.name

    get to_sort_index_url
    assert_select "#changes"
    assert_select "strong", "Claude sorted 4 payments"
    delete sorting_change_url(SortingChange.sole)
    assert_equal before, state(new, ruled, mine, refund)
    assert_match(/put back 4 payments/, flash[:notice])
    assert_ledger_balances
    get to_sort_index_url
    assert_select "form[action=?]", sorting_change_path(SortingChange.sole), 0
  end

  test "undoing leaves alone what has changed since, and works in any order" do
    one, two = add("10"), add("20")
    use "sort_payments", payments: [{payment_id: one.id, category: "Fun"}, {payment_id: two.id, category: "Fun"}]
    use "sort_payments", payments: [{payment_id: one.id, category: "Travel"}]
    first, second = SortingChange.order(:id).to_a

    assert_equal 1, first.undo
    assert_equal ["Travel", true], [one.reload.category.name, two.reload.category.uncategorised?]
    assert_not first.reload.undoable?
    assert_equal 1, second.undo
    assert_equal "Fun", one.reload.category.name
    assert_equal 1, SortingChange.find(first.id).undo
    assert_predicate one.reload.category, :uncategorised?
    delete sorting_change_url(second)
    assert_match(/can't undo that/, flash[:alert])
  end

  test "undoing copes with a category, a rule or a payment that has gone" do
    rule = add_rule("trains", "Transport")
    gone, hat, train = add("10"), add("30", "Example Hat", category: "Shopping"), add("20", "Example Trains")
    use "sort_payments", payments: [gone, hat, train].map { {payment_id: it.id, category: "Fun"} }
    gone.destroy!
    category("Shopping").remove_category
    rule.remove
    get to_sort_index_url
    assert_select "#to-sort-list", 0
    assert_select ".klods-details--plain", /A payment that isn't here any more/
    assert_select ".klods-details--plain", /something you've removed/

    assert_equal 2, SortingChange.sole.undo
    assert_equal [true, true], [hat, train].map { it.reload.category.uncategorised? }
    assert_ledger_balances
  end

  test "older changes are on pages of their own, so they can always be undone" do
    payment = add("10")
    (ToSortController::CHANGES + 1).times { |time| use "sort_payments", payments: [{payment_id: payment.id, category: time.even? ? "Fun" : "Travel"}] }
    oldest = SortingChange.order(:id).first
    other = add("20")
    oldest.update!(items: [{movement_id: other.id, before: {category_id: other.category.id, by_rule: false, kept_from_rules: false}, after: category("Fun").id}])
    other.sort_into(category("Fun"))

    get to_sort_index_url
    assert_select "form[action=?]", sorting_change_path(oldest), 0
    assert_select "nav[aria-label='Pages of changes'] a[rel=next][href=?]", to_sort_index_path(changes: 2, anchor: "changes")
    [2, 99].each do |page|
      get to_sort_index_url(changes: page)
      assert_select "form[action=?]", sorting_change_path(oldest)
    end
    delete sorting_change_url(oldest)
    assert_predicate other.reload.category, :uncategorised?
  end

  test "the owner's choice of no category comes back too" do
    kept = add("10", category: "Fun")
    form = MovementForm.for(kept)
    form.category_id = nil
    assert form.save
    assert_predicate kept.reload, :kept_from_rules?
    use "preview_sorting", payments: [{payment_id: kept.id, category: "Travel"}]
    assert_equal "owner", answer["payments"].sole["sorted_before_by"]
    use "sort_payments", payments: [{payment_id: kept.id, category: "Travel"}]
    SortingChange.sole.undo
    assert_equal [true, true], [kept.reload.kept_from_rules?, kept.category.uncategorised?]
  end

  test "one problem means nothing is changed" do
    payment, transfer = add("10"), add_movement("transfer", "5", account: @account, to_account_id: add_account("Savings").id)
    owner.accounts.create!(kind: "income", name: "Fun")
    good = {payment_id: payment.id, category: "Travel"}
    {
      /no payment with the id #{transfer.id}/ => [good, {payment_id: transfer.id, category: "Fun"}],
      /no category called “Nowhere”/ => [{payment_id: payment.id, category: "Nowhere"}],
      /only for money in/ => [{payment_id: payment.id, category: "Salary"}],
      /only be there once/ => [good, good],
      /either a category or/ => [{payment_id: payment.id}]
    }.each { |words, payments| assert_match words, refusal("sort_payments", payments:) }
    income = add("7", kind: "income")
    assert_match(/say which kind/, refusal("sort_payments", payments: [good, {payment_id: income.id, category: "Fun"}]))
    assert_predicate payment.reload.category, :uncategorised?
    assert_equal 0, SortingChange.count

    use "sort_payments", payments: [{payment_id: income.id, category: "Fun", kind: "income"}]
    use "sort_payments", payments: [{payment_id: income.id, category: "Fun", kind: "income"}]
    assert_equal [false], answer["payments"].pluck("changes")
    assert_equal 1, SortingChange.count
  end

  test "someone else's payments can't be sorted" do
    stranger = User.create!(passkey_handle: "someone-else")
    theirs = add_movement("spending", "5", account: add_account(user: stranger), user: stranger)
    assert_match(/no payment with the id/, refusal("sort_payments", payments: [{payment_id: theirs.id, category: "Fun"}]))
  end

  test "names that are hidden stay hidden, and so do accounts that Tuppence can't see" do
    other = owner.accounts.create!(kind: "unseen", name: "Zelda")
    payment = add("10", "Zelda Example")
    wanted = [{payment_id: payment.id, unseen_account_id: other.id}]
    assert_match(/moving money between accounts/, refusal("sort_payments", payments: wanted))

    allow "sorting", "transfers", "rules"
    use "list_transfers"
    assert_equal [other.id, ToolAnswers::UNSEEN_NAME], answer["unseen_accounts"].sole.values_at("id", "name")
    use "sort_payments", payments: wanted
    assert_equal [nil, ToolAnswers::UNSEEN_NAME, "unseen"], answer["payments"].sole.values_at("name", "category_after", "kind_after")
    assert_no_match(/zelda/i, response.body)
    assert_equal other, payment.reload.category

    use "preview_rules", rules: [{words: "zelda", unseen_account_id: other.id}]
    assert_no_match(/zelda/i, response.body)
    use "add_rules", rules: [{words: "zelda", unseen_account_id: other.id}]
    assert_equal other, CategoryRule.sole.category
    assert_equal 1, RuleChange.sole.undo
    assert_match(/either a category or/, refusal("add_rules", rules: [{words: "zelda"}]))
    assert_match(/no account that Tuppence can't see with the id/, refusal("add_rules", rules: [{words: "zelda", unseen_account_id: @account.id}]))
  end

  test "a suggested transfer can be tried, joined and undone" do
    connect_accounts
    3.times { |week| send_money(week.weeks.ago.to_date - 10) }
    allow "transfers"

    use "list_transfers"
    suggestion = answer["suggestions"].sole
    assert_equal ["Everyday", "Savings", 3, false, nil], suggestion.values_at("from_account", "to_account", "times", "changes_currency", "price")
    assert_equal [nil, nil], suggestion["pairs"].first.values_at("left", "arrived").pluck("name")
    assert_match(/Some names are hidden/, answer["note"])
    assert_no_match(/Robin/, response.body)
    before = movements_now

    wanted = [{suggestion_id: suggestion["suggestion_id"], transfer: true}]
    use "preview_transfers", answers: wanted
    assert_equal 3, answer["answers"].sole["times"]
    assert_equal [before, 0, 0], [movements_now, TransferRule.count, TransferChange.count]

    use "answer_transfers", answers: wanted
    assert_equal 3, answer["answers"].sole["pairs"].size
    assert_equal 3, owner.movements.where(kind: "transfer").count
    send_money(Date.current - 3)
    assert_equal 1, TransferFinder.new(owner).join
    use "list_transfers"
    assert_equal [true, 4, "Claude"], answer["answered"].sole.values_at("transfer", "joined", "answered_by")
    assert_match(/no suggestion with the id/, refusal("answer_transfers", answers: wanted))

    get transfers_url
    assert_select "#changes"
    assert_select "small", /answered by Claude/
    delete transfer_change_url(TransferChange.sole)
    assert_equal [0, 0, 8], [TransferRule.count, owner.movements.where(kind: "transfer").count, owner.movements.count]
    use "list_transfers"
    assert_equal 4, answer["suggestions"].sole["times"]
    assert_ledger_balances
  end

  test "nothing is answered if a pair can't be joined after all" do
    connect_accounts
    2.times { |week| send_money(week.weeks.ago.to_date - 10) }
    allow "transfers"
    use "list_transfers"
    wanted = [{suggestion_id: answer["suggestions"].sole["suggestion_id"], transfer: true}]
    before = movements_now

    joined = 0
    join = Movement.instance_method(:join)
    Movement.define_method(:join) { |arrival, rule:| ((joined += 1) > 1) ? false : join.bind_call(self, arrival, rule:) }
    begin
      assert_match(/Nothing was changed\. 1 of the 2 pairs/, refusal("answer_transfers", answers: wanted))
    ensure
      Movement.define_method(:join, join)
    end
    assert_equal [before, 0, 0], [movements_now, TransferRule.count, TransferChange.count]

    use "answer_transfers", answers: wanted
    assert_equal 2, owner.movements.where(kind: "transfer").count
    assert_ledger_balances
  end

  test "a suggestion can be turned down, and only the owner can change their own answer" do
    connect_accounts
    left, arrived = send_money(Date.current - 10)
    allow "transfers", sees_names: true
    use "list_transfers"
    assert_equal "To Robin", answer["suggestions"].sole["pairs"].sole.dig("left", "name")
    answers = [{suggestion_id: answer["suggestions"].sole["suggestion_id"], transfer: false}]
    %w[preview_transfers answer_transfers].each do |tool|
      use(tool, answers:)
      assert_equal [false, 1, [left.id]], answer["answers"].sole.then { [*it.values_at("transfer", "times"), it["pairs"].map { |pair| pair.dig("left", "payment_id") }] }
    end
    assert_equal 0, owner.movements.where(kind: "transfer").count
    assert_match(/already said/, refusal("answer_transfers", answers: [{leaving_payment_id: left.id, arriving_payment_id: arrived.id, transfer: true}]))

    # The owner's own answer is theirs, so there's nothing of the app's to undo.
    rule = TransferRule.sole
    post transfers_url, params: {transfer: {**rule.slice(:from_account_id, :to_account_id, :leaving_words, :arriving_words), accepted: "true"}}
    assert_nil rule.reload.transfer_change
    assert_not TransferChange.sole.undoable?
    assert_equal 1, owner.movements.where(kind: "transfer").count
  end

  test "money that changed currency once can be joined, though Tuppence doesn't ask about it" do
    connect_accounts(currency: "GBP")
    left, arrived = send_money(Date.current - 20, arriving: "100.00", amount: "880.00")
    shop = add("20")
    allow "transfers"
    use "list_transfers"
    assert_empty answer["suggestions"]

    wanted = [{leaving_payment_id: left.id, arriving_payment_id: arrived.id, transfer: true}]
    use "preview_transfers", answers: wanted
    assert_equal [true, 1], answer["answers"].sole.values_at("changes_currency", "times")
    assert_match(/8\.80kr/, answer["answers"].sole["price"])
    assert_match(/can't be joined up/, refusal("preview_transfers", answers: [{leaving_payment_id: shop.id, arriving_payment_id: arrived.id, transfer: true}]))
    assert_match(/Only a suggestion/, refusal("preview_transfers", answers: [{**wanted.sole, transfer: false}]))
    assert_match(/same kind/, refusal("preview_transfers", answers: wanted * 2))
    assert_match(/either a suggestion_id/, refusal("preview_transfers", answers: [{transfer: true}]))

    use "answer_transfers", answers: wanted
    assert_equal "transfer", left.reload.kind
    assert_equal 1, TransferChange.sole.undo
    assert_equal "spending", left.reload.kind
    assert_ledger_balances
  end

  test "undoing transfers is all or nothing" do
    connect_accounts
    send_money(Date.current - 10, words: ["To Robin", "From Everyday"])
    send_money(Date.current - 9, amount: "70.00", words: ["To Sam", "From Everyday"])
    allow "transfers"
    use "list_transfers"
    use "answer_transfers", answers: answer["suggestions"].map { {suggestion_id: it["suggestion_id"], transfer: true} }
    change = TransferChange.sole
    # Only the second one is to an account that has closed since.
    closed = add_account("Old savings")
    Entry.where(movement: change.transfer_rules.last.movements, account: @savings).update_all(account_id: closed.id)
    BankTransaction.where(movement: change.transfer_rules.last.movements, account: @savings).update_all(account_id: closed.id)
    closed.update_columns(closed_on: Date.current)
    assert_nil change.undo
    assert_equal [2, 2], [TransferRule.count, owner.movements.where(kind: "transfer").count]
    delete transfer_change_url(change)
    assert_match(/is closed/, flash[:alert])
  end

  test "the To sort page doesn't look up each payment that an app sorted by itself" do
    sort = ->(number) do
      changes = (1..number).map { |count| add_bank_payment((count * 10).to_s) }.to_h { |payment| [payment.id, owner.accounts.categories.find_by!(name: "Groceries")] }
      SortingChange.make(ConnectedApp.last, changes)
    end
    sort.call(1)
    get to_sort_index_url
    few = count_queries { get to_sort_index_url }
    SortingChange.delete_all
    sort.call(6)
    assert_equal few, count_queries { get to_sort_index_url }
  end

  private

  def count_queries(&)
    count = 0
    ActiveSupport::Notifications.subscribed(->(*) { count += 1 }, "sql.active_record", &)
    count
  end

  def add_bank_payment(amount)
    account = owner.accounts.money.first
    add_movement("spending", amount, account:, description: "Example Shop").tap do |movement|
      account.bank_transactions.create!(source: "example", date: movement.date, minor_units: -Integer(amount) * 100, movement:,
        details: {status: "BOOK", credit_debit_indicator: "DBIT", transaction_amount: {amount:, currency: account.currency}, creditor: {name: "Example Shop"}})
    end
  end

  def allow(*scopes, sees_names: false)
    token = make_token(scopes: ["tuppence:read", *scopes.map { "tuppence:#{it}" }].join(" "))
    token.connected_app.update!(sees_names:)
    @token = token.plaintext_token
  end

  def add(amount, description = "Example Shop", kind: "spending", category: nil) = add_movement(kind, amount, account: @account, description:, category_id: (category(category).id if category))

  def category(name) = owner.accounts.categories.find_by!(kind: "spending", name:)

  def add_rule(words, name) = owner.category_rules.new(words:, category: category(name)).tap { assert it.change({}) }

  def state(*movements) = movements.map { |movement| movement.reload.then { [it.category, it.category_rule_id, it.kept_from_rules] } }

  def movements_now = owner.movements.reload.order(:id).map { |movement| [movement.id, movement.kind, movement.transfer_rule_id] }

  def connect_accounts(currency: "DKK") = @savings = add_account("Savings", currency:)

  # Money that leaves one account and arrives in the other the next day, as their banks say it.
  def send_money(day, amount: "500.00", arriving: amount, words: ["To Robin", "From Everyday"])
    [[@account, "-#{amount}", words.first, day], [@savings, arriving, words.last, day + 1]].map do |account, money, name, date|
      details = bank_payment(money, name, on: date)
      details["transaction_amount"]["currency"] = account.currency
      payment = BankPayment.new(details, account.currency)
      movement = add_movement(payment.money.positive? ? "income" : "spending", payment.money.abs.to_plain_s, account:, description: name, date:)
      account.bank_transactions.create!(source: "example", date:, minor_units: payment.money.minor_units, details:, movement:)
      movement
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
