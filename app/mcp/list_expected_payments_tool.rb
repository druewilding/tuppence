# Lets AI apps see which payments the owner is waiting for, if the owner has said they may.
class ListExpectedPaymentsTool < MCP::Tool
  extend ExpectedPaymentTools

  # How long to mention the ones that have arrived, in days.
  LATELY = 14

  tool_name "list_expected_payments"
  title "Expected payments"
  description <<~TEXT.squish
    Lists what Tuppence's owner has spent, or is about to, that hasn't left their account yet, and what has arrived in the last #{LATELY} days.
    Use it when they ask what they're waiting for, before changing any of these, and whenever safe_to_spend says that some may have arrived.
    Tuppence ticks off the ones it's sure about. If might_be has a payment that's clearly the same thing, tick it off with tick_off_expected_payment. If there's any doubt, ask the owner first.
  TEXT

  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema type: "object", properties: {}, additionalProperties: false

  output_schema(
    type: "object",
    properties: {
      waiting: {type: "array", items: ExpectedPaymentTools::WAITING},
      arrived: {type: "array", items: ExpectedPaymentTools::ARRIVED}
    },
    required: %w[waiting arrived],
    additionalProperties: false
  )

  class << self
    def call(server_context:)
      explaining_problems do
        app = expecting_app(server_context)
        all = app.user.expected_payments.includes(:account, :category)
        answer_with(waiting: describe_waiting(all.waiting.oldest_first, app), arrived: describe_arrived(all.arrived_lately(LATELY).to_a, app))
      end
    end
  end
end
