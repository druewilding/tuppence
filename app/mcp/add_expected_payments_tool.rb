# Lets AI apps keep money back for payments the owner tells them about, if the owner has said they may.
class AddExpectedPaymentsTool < MCP::Tool
  extend ExpectedPaymentTools

  MOST = 20

  NO_NOTES = "The owner hasn't let you write notes. Add it again without the note, and tell them that if they'd like you to write notes, they need to disconnect you from Tuppence, " \
    "connect you again, and leave the box about their notes ticked"

  tool_name "add_expected_payments"
  title "Expect payments"
  description <<~TEXT.squish
    Keeps money back for payments that haven't left the owner's account yet, so that what's safe to spend is right in the meantime.
    Use it when the owner says that they've spent something, or are about to, such as "I just bought cinema tickets for 192 kr". Do it straight away, without asking first.
    Send everything they mentioned at once: if one has a problem, none are added. "About" is fine for an amount.
    If they say they've paid something that was already expected, don't add it again.
    Choose the category from list_categories that fits best, or leave it out if none do. It comes off that category in their plan, and the payment is put in it when it arrives.
    Anything to be paid after the plan's last day doesn't change what's safe to spend until the next plan.
    If they've told you more about it, such as who they were with, put that in note, as close to their own words as you can. It's copied to the real payment when that arrives. If they tell you more later, use write_notes.
    Some may have arrived already. Those are in arrived, and nothing is kept back for them. If might_be isn't empty, ask the owner whether that's the same payment.
    Afterwards, say which account you used, and use safe_to_spend if they'd like to know what's left.
  TEXT

  annotations read_only_hint: false, destructive_hint: false, idempotent_hint: false, open_world_hint: false

  input_schema(
    type: "object",
    properties: {
      payments: {
        type: "array",
        minItems: 1,
        maxItems: MOST,
        items: {
          type: "object",
          properties: {
            name: {type: "string", minLength: 1, maxLength: 200, description: "The name of the shop, place or person, as a bank would write it, such as Grand Teater. Tuppence recognises the payment by it, so leave out other words if you know the name"},
            minor_units: {type: "integer", minimum: 1, maximum: 10**15, description: "About how much, in the currency's smallest unit, such as øre or pence"},
            currency: {type: "string", enum: Money::DECIMAL_PLACES.keys},
            category: {type: "string", description: "The name of one of the owner's spending categories"},
            account: {type: "string", description: "The name of the account it's paid from, from safe_to_spend. Leave it out unless the owner said, and Tuppence uses the one they usually pay for that category from, or says if it can't tell"},
            paid_on: {type: "string", format: "date", description: "The day it was paid, or will be. Leave it out for today"},
            note: {type: "string", maxLength: Noted::LONGEST, description: "What the owner would like to remember about it, if they've said anything. Only if they let you write notes"}
          },
          required: %w[name minor_units currency],
          additionalProperties: false
        }
      }
    },
    required: %w[payments],
    additionalProperties: false
  )

  output_schema(
    type: "object",
    properties: {
      waiting: {type: "array", items: ExpectedPaymentTools::WAITING},
      arrived: {type: "array", items: ExpectedPaymentTools::ARRIVED, description: "The ones whose payments were here already"}
    },
    required: %w[waiting arrived],
    additionalProperties: false
  )

  class << self
    include SafeToSpendAnswer

    def call(server_context:, payments:)
      explaining_problems do
        app = expecting_app(server_context)
        refuse(NO_NOTES) if payments.any? { |payment| payment[:note].present? } && !app.writes_notes?
        drafts = payments.map { |payment| draft(payment, app) }
        ExpectedPayment.transaction { drafts.each(&:save!) }
        ExpectedPaymentFinder.new(app.user).call
        added = app.user.expected_payments.includes(:account, :category).where(id: drafts.map(&:id)).oldest_first.to_a
        waiting, arrived = added.partition(&:waiting?)
        answer_with(waiting: describe_waiting(waiting, app), arrived: describe_arrived(arrived, app))
      end
    rescue SafeToSpendAnswer::UnknownAccount => error
      problem(error.message)
    end

    private

    def draft(payment, app)
      name = payment[:name].squish
      category = find_category(payment[:category], app.user) if payment[:category]
      expected = app.user.expected_payments.new(name:, minor_units: payment[:minor_units], paid_on: read_day(payment[:paid_on]) || Date.current,
        category:, account: find_account(payment, category, app.user), note: payment[:note], connected_app: app, made_by: app.name)
      refuse("#{name}: #{expected.errors.full_messages.to_sentence.downcase_first}") unless expected.valid?
      expected
    end

    # Compares what apps are shown.
    def find_category(name, user)
      user.accounts.categories.where(kind: "spending").find { |category| HiddenNumbers.hide(category.name).casecmp?(name.squish) } ||
        refuse("There's no spending category called “#{name}”. See list_categories, or leave it out")
    end

    # The one they said, or the only one with this currency. Otherwise it's where they usually pay for this category, or the only one in
    # the plan, or the only one with this category in the plan.
    def find_account(payment, category, user)
      currency = payment[:currency]
      if payment[:account]
        account = find_accounts(user, [payment[:account]]).first
        return account if account.currency == currency

        refuse("#{HiddenNumbers.hide(account.name)} is in #{account.currency}, not #{currency}. If they paid in another currency, ask about how much it was in #{account.currency}")
      end

      open = user.accounts.money.active.where(currency:).order(:name).to_a
      refuse("None of the owner's accounts are in #{currency}. Ask which account they paid from, and about how much it was in its currency") if open.empty?
      usual = ExpectedPayment.usual_account(open, category:) if open.many?
      return usual if usual

      lines = user.current_plan&.saved_lines.to_a
      planned = open & user.current_plan&.ordered_accounts.to_a
      budgeted = planned.select { |account| category && lines.any? { |line| line.account_id == account.id && line.category_id == category.id } }
      [open, planned, budgeted].find(&:one?)&.first ||
        refuse("It isn't clear which account #{payment[:name].squish} is paid from. Ask the owner: it could be #{open.map { |account| HiddenNumbers.hide(account.name) }.to_sentence(two_words_connector: " or ", last_word_connector: " or ")}")
    end

    def refuse(words) = raise(ExpectedPaymentTools::BadPayments, "Nothing was added. #{words}.")
  end
end
