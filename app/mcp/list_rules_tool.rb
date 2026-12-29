# Lets AI apps see the owner's rules for sorting payments.
class ListRulesTool < MCP::Tool
  extend RuleTools

  tool_name "list_rules"
  title "Rules"
  description <<~TEXT.squish
    Lists the owner's rules for sorting payments into categories, such as "anything from Example Supermarket is Groceries".
    Use it when they ask about their rules, and before you add or remove any.
  TEXT

  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema type: "object", properties: {}, additionalProperties: false

  output_schema(
    type: "object",
    properties: {
      rules: {
        type: "array",
        items: {
          type: "object",
          properties: {
            id: {type: "integer"},
            **RuleTools::RULE,
            added_by: {type: ["string", "null"], description: "The app that added it, or null if the owner did or has changed it since"}
          },
          required: ["id", *RuleTools::RULE.keys.map(&:to_s), "added_by"],
          additionalProperties: false
        }
      }
    },
    required: %w[rules],
    additionalProperties: false
  )

  class << self
    def call(server_context:)
      explaining_problems do
        user = rules_app(server_context).user
        rules = user.category_rules.includes(:category, :rule_change).order(:id)
        counts = user.movements.where(category_rule: rules).group(:category_rule_id).count
        answer_with(rules: rules.map { |rule| {id: rule.id, **describe_rule(rule, counts.fetch(rule.id, 0)), added_by: rule.rule_change&.app_name} })
      end
    end
  end
end
