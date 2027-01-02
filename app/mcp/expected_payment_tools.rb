# What the tools for payments the owner is expecting have in common. ExpectedPayment does the work, and
# ExpectedPaymentFinder finds what they turned out to be.
module ExpectedPaymentTools
  include ToolAnswers

  NOT_ALLOWED = "The owner hasn't let you look after the payments they're expecting. They can add them on Tuppence's Expected page. If they'd like you to do it, " \
    "they need to disconnect you from Tuppence, connect you again, and leave the box about payments they're expecting ticked when Tuppence asks."

  # A real payment. The shop's name is only there if this app may know it.
  PAYMENT = {
    type: "object",
    properties: {
      payment_id: {type: "integer"},
      name: {type: ["string", "null"], description: "Null if it's hidden, as it could be a person's"},
      amount: ToolAnswers::AMOUNT,
      date: {type: "string", format: "date"},
      account: {type: "string"}
    },
    required: %w[payment_id name amount date account],
    additionalProperties: false
  }.freeze

  EXPECTED_FIELDS = {
    id: {type: "integer"},
    name: {type: "string"},
    amount: ToolAnswers::AMOUNT.merge(description: "About how much the owner expected"),
    category: {type: ["string", "null"]},
    account: {type: "string"},
    paid_on: {type: "string", format: "date"},
    own_note: ToolAnswers::OWN_NOTE
  }.freeze

  WAITING = {
    type: "object",
    properties: {
      **EXPECTED_FIELDS,
      might_be: {type: "array", items: PAYMENT, description: "Payments that have arrived and could be this one, with the likeliest first. Tuppence wasn't sure enough to tick it off by itself"}
    },
    required: [*EXPECTED_FIELDS.keys.map(&:to_s), "might_be"],
    additionalProperties: false
  }.freeze

  ARRIVED = {
    type: "object",
    properties: {**EXPECTED_FIELDS, payment: PAYMENT},
    required: [*EXPECTED_FIELDS.keys.map(&:to_s), "payment"],
    additionalProperties: false
  }.freeze

  class NotAllowed < StandardError; end
  class BadPayments < StandardError; end

  private

  def expecting_app(server_context)
    raise NotAllowed, NOT_ALLOWED unless server_context.auth_info.scope?(McpEndpoint::EXPECTED_SCOPE)

    connected_app(server_context)
  end

  def explaining_problems
    yield
  rescue NotAllowed, BadPayments, ToolAnswers::BadDate => error
    problem(error.message)
  rescue ActiveRecord::StatementTimeout
    problem(ToolAnswers::BUSY)
  end

  # All of these, or a problem if any aren't waiting.
  def waiting_with(ids, user)
    found = user.expected_payments.waiting.includes(:account, :category).where(id: ids).to_a
    missing = ids - found.map(&:id)
    raise BadPayments, "Nothing was changed, because the owner isn't waiting for a payment with the id #{missing.to_sentence}. Use list_expected_payments to see them." if missing.any?

    found
  end

  def describe_waiting(some, app)
    finder = ExpectedPaymentFinder.new(app.user)
    some.map do |expected|
      might_be = finder.maybe(expected, app:).map { |payment| describe_payment(payment.movement, finder.names_for_app(app)) }
      {**describe_expected(expected, app), might_be:}
    end
  end

  def describe_arrived(some, app)
    return [] if some.empty?

    names = PayeeSummary.new(app.user, days: some.map { |expected| expected.movement.date }.min.., show_names: app.sees_names?).names
    some.map { |expected| {**describe_expected(expected, app), payment: describe_payment(expected.movement, names)} }
  end

  def describe_expected(expected, app)
    {
      id: expected.id, name: HiddenNumbers.hide(expected.name), amount: amount(expected.money), category: (HiddenNumbers.hide(expected.category.name) if expected.category),
      account: HiddenNumbers.hide(expected.account.name), paid_on: expected.paid_on.iso8601,
      # Once it has arrived, the payment's is the one that the owner sees and changes.
      own_note: own_note((expected.movement || expected).note, app)
    }
  end

  def describe_payment(movement, names)
    entry = movement.money_entries.find { |some| some.money.negative? } || movement.money_entries.first
    {payment_id: movement.id, name: names[movement.id], amount: amount(entry.money.abs), date: movement.date.iso8601, account: HiddenNumbers.hide(entry.account.name)}
  end
end
