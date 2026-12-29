# Lets AI apps ask what's safe to spend. The sums are in SafeToSpend.
class SafeToSpendTool < MCP::Tool
  DEMO_NOTE = "This is made-up demo data, not the owner's real money. Say so whenever you use these figures."

  AMOUNT_SCHEMA = {
    type: "object",
    properties: {
      minor_units: {type: "integer", description: "The amount in the currency's smallest unit, such as øre or pence"},
      currency: {type: "string", description: "The ISO 4217 currency code"},
      formatted: {type: "string", description: "The same amount, ready to show"}
    },
    required: %w[minor_units currency formatted],
    additionalProperties: false
  }.freeze

  tool_name "safe_to_spend"
  title "Safe to spend"
  description <<~TEXT.squish
    Says how much money Tuppence's owner can spend, after upcoming bills and money they've set aside.
    Use it when they ask what's safe to spend, what they have left, or whether they can afford something.
    There's one answer for each currency: never add them together or convert between them.
    For now, every figure is made-up demo data.
  TEXT

  # It only reads, and only from Tuppence.
  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema type: "object", properties: {}, additionalProperties: false

  output_schema(
    type: "object",
    properties: {
      demo: {type: "boolean", description: "Whether the figures are made up"},
      note: {type: "string"},
      currencies: {
        type: "array",
        items: {
          type: "object",
          properties: {
            safe_to_spend: AMOUNT_SCHEMA,
            balance: AMOUNT_SCHEMA,
            upcoming_bills: AMOUNT_SCHEMA,
            set_aside: AMOUNT_SCHEMA
          },
          required: %w[safe_to_spend balance upcoming_bills set_aside],
          additionalProperties: false
        }
      }
    },
    required: %w[demo note currencies],
    additionalProperties: false
  )

  class << self
    def call(**)
      answer = {demo: true, note: DEMO_NOTE, currencies: SafeToSpend.demo.map { |safe| currency_answer(safe) }}

      # The same answer twice, since some apps only read the text.
      MCP::Tool::Response.new([{type: "text", text: answer.to_json}], structured_content: answer)
    end

    private

    def currency_answer(safe)
      {
        safe_to_spend: amount(safe.amount),
        balance: amount(safe.balance),
        upcoming_bills: amount(safe.upcoming_bills),
        set_aside: amount(safe.set_aside)
      }
    end

    def amount(money) = {minor_units: money.minor_units, currency: money.currency, formatted: money.to_s}
  end
end
