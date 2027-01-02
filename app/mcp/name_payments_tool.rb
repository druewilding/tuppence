# Lets AI apps give payments the owner's own names, if the owner has said they may. NameChange does it.
class NamePaymentsTool < MCP::Tool
  extend ToolAnswers

  NOT_ALLOWED = "The owner hasn't let you name payments. If they'd like you to, they need to disconnect you from Tuppence, connect you again, " \
    "and leave the box about their own names ticked when Tuppence asks. Until then, give them the link to each payment, from find_payments, so that they can do it."

  # Names decide which payments belong together, so an app could call one something and see whether anything hidden changes.
  NEEDS_NAMES = "You can see the owner's own names for payments, but you can only give payments names if you may see everyone's names too, as you could otherwise guess the hidden ones. " \
    "The owner can turn that on with “Show names” on Tuppence's AI apps page, without connecting you again. They can also name payments themselves, from the link that find_payments gives."

  class BadNames < StandardError; end

  tool_name "name_payments"
  title "Name payments"
  description <<~TEXT.squish
    Gives payments the owner's own names, which Tuppence shows after the bank's, such as "PAYPAL PAYMENT (Dropbox)". The bank's words never change.
    Use it when the owner tells you what a payment really was, such as "that one was Dropbox", or says yes when you ask, such as "Is this payment for Dropbox?"
    Banks can say the same about all sorts of things, so help them with vague ones if they'd like that: find them with find_payments, say what each cost and when, and ask. A guess isn't enough: only name what they've said or agreed to.
    Give every payment for the same bill exactly the same name, such as the one from last year too. Then Tuppence can see that it's a regular bill, and show_bills_ahead has it. It takes two for something yearly and three for something quarterly.
    Keep it short, such as "Dropbox". If a payment has an own_name already, say what it is before you change it. Leave name empty to take it away.
    Only payments from a bank can have one, as the owner has already said what the others are called.
    Send them all at once: if one has a problem, none are changed. The owner can undo each batch on Tuppence's Money page.
  TEXT

  annotations read_only_hint: false, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema(
    type: "object",
    properties: {
      payments: {
        type: "array",
        minItems: 1,
        maxItems: NameChange::MOST,
        items: {
          type: "object",
          properties: {
            payment_id: {type: "integer", description: "From find_payments"},
            name: {type: "string", maxLength: 200, description: "The owner's own name for it. Empty to take away the one it has"}
          },
          required: %w[payment_id name],
          additionalProperties: false
        }
      }
    },
    required: %w[payments],
    additionalProperties: false
  )

  output_schema(
    **object(
      payments: {
        type: "array",
        items: object(
          **ToolAnswers::PAYMENT,
          own_name_before: ToolAnswers::OWN_NAME.merge(description: "Null if it had none"),
          own_name: ToolAnswers::OWN_NAME.merge(description: "Null if it has none now"),
          changed: {type: "boolean", description: "False if it was called that already"}
        )
      },
      changes_in_all: {type: "integer"}
    )
  )

  class << self
    def call(server_context:, payments:)
      return problem(NOT_ALLOWED) unless server_context.auth_info.scope?(McpEndpoint::NAMES_SCOPE)

      app = connected_app(server_context)
      return problem(NEEDS_NAMES) unless app.sees_names?

      names = payments.to_h { |some| [some[:payment_id], some[:name].squish.presence] }
      raise BadNames, "Each payment can only be there once." if names.size < payments.size

      before = find(names.keys, app)
      NameChange.make(app, names)
      after = find(names.keys, app)
      answer = names.keys.map { |id| describe(before.fetch(id), after.fetch(id)) }
      answer_with(payments: answer, changes_in_all: answer.count { |payment| payment[:changed] })
    rescue BadNames, NameChange::Problem => error
      problem("Nothing was changed. #{error.message}")
    rescue ActiveRecord::StatementTimeout
      problem(ToolAnswers::BUSY)
    end

    private

    def find(ids, app)
      found = PayeeSummary.new(app.user, show_names: true, show_own_names: true, among: app.user.movements.where(id: ids)).payments.index_by(&:movement_id)
      missing = ids - found.keys
      raise BadNames, "There's no payment with the id #{missing.first} that can have a name. It may be a transfer now." if missing.any?

      found
    end

    def describe(before, after)
      {**describe_payment(after), own_name_before: before.own_name, own_name: after.own_name, changed: before.own_name != after.own_name}
    end
  end
end
