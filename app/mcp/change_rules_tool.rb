# Lets AI apps change the owner's rules, if the owner has said they may.
class ChangeRulesTool < MCP::Tool
  extend RuleTools

  tool_name "change_rules"
  title "Change rules"
  description <<~TEXT.squish
    Changes some of the owner's rules for sorting payments, such as their words or category, or so that they sort money in too, and sorts everything again with them.
    Use it when the owner has seen what would be different, from preview_rules, and said yes. It's better than removing a rule and adding another, as the owner can undo it in one go.
    Send all the changes at once: if one has a problem, nothing is changed. If one rule takes the words another had, put the other one first.
    The owner can undo each batch on Tuppence's Rules page.
  TEXT

  annotations read_only_hint: false, destructive_hint: true, idempotent_hint: false, open_world_hint: false

  input_schema type: "object", properties: {changes: RuleTools::CHANGES}, required: %w[changes], additionalProperties: false
  output_schema(**RuleTools::SAVED)

  class << self
    def call(server_context:, changes:)
      explaining_problems do
        app = rules_app(server_context)
        rules = draft_changes(changes, server_context)
        RuleChange.change(rules, user: app.user, app_name: app.name) || refuse_invalid(rules, app)
        answer_with(**describe_saved(rules, app))
      end
    end
  end
end
