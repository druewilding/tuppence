# Lets AI apps see what's in the plan the owner is using, if the owner has said they may.
class ShowPlanTool < MCP::Tool
  extend PlanTools

  tool_name "show_plan"
  title "Show the plan"
  description <<~TEXT.squish
    Lists everything in the owner's plan until payday, with how much of each has been used and what the plan leaves in each account.
    Use it when they ask what's in their plan or what's still to be paid, and always before change_plan, to see what's there already and get its ids.
    To say what they can spend, use safe_to_spend instead.
  TEXT

  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema(type: "object", properties: {}, additionalProperties: false)

  output_schema(**PlanTools::SCHEMA)

  class << self
    def call(server_context:)
      explaining_problems { plan_answer(current_plan(planning_app(server_context).user), buckets: may_see_buckets?(server_context)) }
    end
  end
end
