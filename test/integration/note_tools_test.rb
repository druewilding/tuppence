require "test_helper"

# What AI apps can do with the owner's notes on payments, and how the owner undoes it.
class NoteToolsTest < ActionDispatch::IntegrationTest
  include LedgerHelpers
  include BankHelpers

  setup do
    travel_to Date.new(2026, 12, 30).noon
    sign_in_as_owner
    @account = add_account(starting_balance: "5000", opened_on: Date.new(2024, 12, 1))
    allow "notes", "expected"
  end

  test "an app needs the owner's permission to write notes, see them, or find payments by them" do
    payment = add "90"
    payment.update!(note: "Dinner with Sam")
    expected = expect("Harbour Café", note: "Cake with Sam")
    allow "expected", "names", sees_names: true
    assert_match(/box about their notes/, refusal("write_notes", notes: [{payment_id: payment.id, note: "Lunch"}]))
    dinner = {name: "Example Bistro", minor_units: 480_00, currency: "DKK"}
    assert_match(/Nothing was added.*without the note/, refusal("add_expected_payments", payments: [{**dinner, note: "Lunch"}]))
    use "find_payments", words: "dinner"
    assert_empty answer["payments"]
    ["find_payments", "list_expected_payments"].each do |tool|
      use tool
      assert_no_match(/Sam/, response.body)
    end
    use "add_expected_payments", payments: [dinner]
    assert_nil answer["waiting"].sole["own_note"]

    allow "notes"
    assert_match(/payments they're expecting/, refusal("write_notes", notes: [{expected_id: expected.id, note: "Lunch"}]))
    assert_equal [0, "Cake with Sam"], [NoteChange.count, expected.reload.note]
    use "find_payments", words: "dinner sam"
    assert_equal [payment.id, "Dinner with Sam"], answer["payments"].sole.values_at("payment_id", "own_note")
  end

  test "the owner tells an app about dinner a bit at a time, and the payment gets the note when it arrives" do
    use "add_expected_payments", payments: [{name: "Example Bistro", minor_units: 480_00, currency: "DKK", note: "With a friend"}]
    id, note = answer["waiting"].sole.values_at("id", "own_note")
    assert_equal "With a friend", note
    use "write_notes", notes: [{expected_id: id, note: "With a friend.\nThe dessert was ridiculous"}]
    assert_equal [{"payment_id" => nil, "expected_id" => id, "own_note_before" => "With a friend", "own_note" => "With a friend.\nThe dessert was ridiculous", "changed" => true}], answer["notes"]

    payment = add "482", "Example Bistro A/S"
    ExpectedPaymentFinder.new(owner).call
    assert_equal "With a friend.\nThe dessert was ridiculous", payment.reload.note
    # It has arrived since the app last looked.
    use "write_notes", notes: [{expected_id: id, note: "With a friend. Best dessert ever"}]
    assert_equal payment.id, answer["notes"].sole["payment_id"]
    use "list_expected_payments"
    assert_equal "With a friend. Best dessert ever", answer["arrived"].sole["own_note"]
    use "find_payments", words: "dessert"
    assert_equal payment.id, answer["payments"].sole["payment_id"]

    get movements_url
    assert_select "#written", "What AI apps have written"
    assert_select "strong", text: "Claude changed 1 note", count: 2
    delete note_change_url(NoteChange.last)
    assert_match(/put back 1 note/, flash[:notice])
    assert_equal ["With a friend.\nThe dessert was ridiculous"], [payment, owner.expected_payments.sole].map { |one| one.reload.note }.uniq
    assert owner.expected_payments.sole.untick
    assert_nil payment.reload.note
  end

  test "an app can't write over what it can't have seen" do
    payment = add "90", "Example Bistro"
    payment.update!(note: "By the harbour")
    expected = expect("Example Bistro", "90", note: "With a friend")
    assert expected.tick_off(payment)
    words = refusal("write_notes", notes: [{expected_id: expected.id, note: "Lunch"}])
    assert_match(/Its payment_id is #{payment.id}/, words)
    assert_equal "By the harbour\nWith a friend", payment.reload.note

    payment.update!(note: "Call them on 12 34 56 78\nabout the table")
    assert_match(/hidden from you/, refusal("write_notes", notes: [{payment_id: payment.id, note: "Lunch"}]))
    use "find_payments"
    assert_equal "Call them on [number hidden]\nabout the table", answer["payments"].sole["own_note"]
  end

  test "an app can't change a transfer's note, as it can't see it" do
    payment, expected = add("90"), expect("Online Payment", "90")
    assert expected.tick_off(payment)
    payment.reload.update!(kind: "transfer", note: "From my wages")
    [{payment_id: payment.id}, {expected_id: expected.id}].each do |id|
      assert_match(/is a transfer now/, refusal("write_notes", notes: [{**id, note: "For lunch"}]))
    end
    assert_equal ["From my wages", 0], [payment.reload.note, NoteChange.count]
  end

  test "saving an expected payment's form keeps a note that an app has written since it was opened" do
    expected = expect("Harbour Café")
    get edit_expected_payment_url(expected)
    assert_select "input[type=hidden][name='expected_payment[note_was]']", 1
    use "write_notes", notes: [{expected_id: expected.id, note: "With a friend.\nRidiculous dessert"}]
    save = ->(**fields) { patch expected_payment_url(expected), params: {expected_payment: {name: "Harbour Café", amount: "60", account_id: @account.id, category_id: "", paid_on: Date.current, **fields}} }

    save.call(note: "", note_was: "", amount: "")
    assert_response :unprocessable_content
    assert_select "textarea", /Ridiculous dessert/
    save.call(note: "", note_was: "")
    assert_equal [60_00, "With a friend.\nRidiculous dessert"], [expected.reload.minor_units, expected.note]
    save.call(note: "With a friend.\r\nRidiculous dessert", note_was: "With a friend.\r\nRidiculous dessert")
    assert_equal "With a friend.\nRidiculous dessert", expected.reload.note
    save.call(note: "", note_was: expected.note)
    assert_nil expected.reload.note
  end

  test "it does all of them or none, and undoing leaves alone what has changed since" do
    one, two = add("10"), add("20")
    write = ->(*notes) { {notes: [one, two].zip(notes).map { |payment, note| {payment_id: payment.id, note:} }} }
    {[{payment_id: one.id, note: "Tea"}, {payment_id: 999_999, note: "Cake"}] => /no payment with the id 999999/, [{note: "Tea"}] => /either a payment_id or an expected_id/,
     [{payment_id: one.id, expected_id: 1, note: "Tea"}] => /either a payment_id or an expected_id/, [{payment_id: one.id, note: "Tea"}] * 2 => /only be there once/,
     [{expected_id: 999_999, note: "Tea"}] => /isn't expecting/}.each { |notes, words| assert_match words, refusal("write_notes", notes:) }
    assert_equal [nil, 0], [one.reload.note, NoteChange.count]
    use "write_notes", **write.call("", "  ")
    assert_equal [0, 0], [answer["changes_in_all"], NoteChange.count]

    use "write_notes", **write.call("Tea", "Cake")
    two.reload.update!(note: "Scones")
    get movements_url
    assert_select "#written ~ *, .money-row__what small", /No note → Tea/
    delete note_change_url(NoteChange.sole)
    assert_match(/put back 1 note.*1 note changed since then, so I left it alone/, flash[:notice])
    assert_equal [nil, "Scones"], [one, two].map { |payment| payment.reload.note }
    delete note_change_url(NoteChange.sole)
    assert_match(/can't undo that any more/, flash[:alert])
  end

  test "the Money page copes with notes on payments that have gone" do
    expected, payment = expect("Harbour Café"), add("10")
    use "write_notes", notes: [{expected_id: expected.id, note: "Cake"}, {payment_id: payment.id, note: "Tea"}]
    get movements_url
    assert_select "a[href=?]", edit_expected_payment_path(expected)
    payment.reload.destroy!
    expected.reload.remove
    get movements_url
    assert_response :success
    assert_select "#money-month", /no longer expecting.*isn't here any more/m
  end

  private

  def expect(name, amount = "50", **) = owner.expected_payments.create!(name:, amount:, account: @account, paid_on: Date.current, **)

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
