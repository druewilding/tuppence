# Lets AI apps say which payment an expected one turned out to be, if the owner has said they may.
class TickOffExpectedPaymentTool < MCP::Tool
  extend ExpectedPaymentTools

  tool_name "tick_off_expected_payment"
  title "Tick off an expected payment"
  description <<~TEXT.squish
    Says that a payment the owner was expecting has arrived, so its money no longer needs keeping back. The payment is put in the category they said, unless they've sorted it themselves.
    Use it when might_be in list_expected_payments has a payment that's clearly the same thing, or the owner says which one it is.
    If it isn't clear, ask them. If they aren't going to pay it after all, use remove_expected_payments instead.
    The owner can undo it on Tuppence's Expected page.
  TEXT

  annotations read_only_hint: false, destructive_hint: false, idempotent_hint: false, open_world_hint: false

  input_schema(
    type: "object",
    properties: {
      id: {type: "integer", description: "The expected payment's id"},
      payment_id: {type: "integer", description: "The payment's id, from its might_be"}
    },
    required: %w[id payment_id],
    additionalProperties: false
  )

  output_schema(type: "object", properties: {arrived: ExpectedPaymentTools::ARRIVED}, required: %w[arrived], additionalProperties: false)

  class << self
    def call(server_context:, id:, payment_id:)
      explaining_problems do
        app = expecting_app(server_context)
        expected = waiting_with([id], app.user).sole
        payment = app.user.movements.find_by(id: payment_id)
        unless payment && expected.tick_off(payment, by: app.name)
          raise ExpectedPaymentTools::BadPayments, "Nothing was changed, because that payment can't be this one. Use list_expected_payments to see which it might be."
        end

        answer_with(arrived: describe_arrived([expected.reload], app).sole)
      end
    end
  end
end
