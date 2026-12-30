# Lets AI apps ask what's safe to spend.
class SafeToSpendTool < MCP::Tool
  extend SafeToSpendAnswer

  tool_name "safe_to_spend"
  title "Safe to spend"
  description <<~TEXT.squish
    Says how much money Tuppence's owner can spend until payday, from each account in their plan and altogether in each currency.
    Use it when they ask what's safe to spend, what they have left, or whether they can afford something.
    safe_to_spend is the balance without what's still to be paid, what's for everyday spending and what's put aside.
    To say whether they can afford something everyday, such as a meal out, look at what's left in that category of everyday_categories first.
    still_to_arrive isn't in safe_to_spend, so mention it separately. If safe_to_spend is less than zero but once_it_arrives isn't, the plan fits and is only waiting for that money, so say that rather than worrying them. If once_it_arrives is less than zero too, the plan doesn't fit.
    Payments after checked_on may be missing, so say so if that's more than a few days ago.
    An account without safe_to_spend isn't in the plan: say what's in it, but not that it's safe to spend.
    Never add currencies together or convert between them.
  TEXT

  # It only reads, and only from Tuppence.
  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema type: "object", properties: {}, additionalProperties: false

  output_schema(**SafeToSpendAnswer::SCHEMA)

  class << self
    def call(server_context:)
      safe_to_spend_answer(connected_app(server_context).user, may_plan: server_context.auth_info.scope?(McpEndpoint::PLANS_SCOPE))
    end
  end
end
