# Lets AI apps stop waiting for payments that aren't coming, if the owner has said they may.
class RemoveExpectedPaymentsTool < MCP::Tool
  extend ExpectedPaymentTools

  tool_name "remove_expected_payments"
  title "Stop expecting payments"
  description <<~TEXT.squish
    Stops waiting for payments, so that their money is no longer kept back.
    Use it when the owner says that something was cancelled or was a mistake. To change one, remove it and add another.
    Never use it for one that has arrived: use tick_off_expected_payment for that. The owner can undo it on Tuppence's Expected page.
  TEXT

  annotations read_only_hint: false, destructive_hint: true, idempotent_hint: false, open_world_hint: false

  input_schema(
    type: "object",
    properties: {ids: {type: "array", minItems: 1, maxItems: 100, items: {type: "integer"}, description: "Their ids, from list_expected_payments"}},
    required: %w[ids],
    additionalProperties: false
  )

  output_schema(
    type: "object",
    properties: {removed: {type: "array", items: {type: "string"}, description: "The name of each one"}},
    required: %w[removed],
    additionalProperties: false
  )

  class << self
    def call(server_context:, ids:)
      explaining_problems do
        app = expecting_app(server_context)
        some = waiting_with(ids.uniq, app.user)
        ExpectedPayment.transaction { some.each { |expected| expected.remove(by: app.name) } }
        answer_with(removed: some.map { |expected| HiddenNumbers.hide(expected.name) })
      end
    end
  end
end
