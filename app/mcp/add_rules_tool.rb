# Lets AI apps add rules for sorting payments, if the owner has said they may.
class AddRulesTool < MCP::Tool
  extend RuleTools

  tool_name "add_rules"
  title "Add rules"
  description <<~TEXT.squish
    Adds rules for sorting payments into categories, and sorts old payments with them straight away. New ones are sorted as they arrive.
    Use it when the owner has seen what the rules would do, from preview_rules, and said yes to them.
    Send all the rules at once: if one has a problem, none are added. The owner can undo each batch on Tuppence's Rules page.
  TEXT

  annotations read_only_hint: false, destructive_hint: false, idempotent_hint: false, open_world_hint: false

  input_schema(**RuleTools::DRAFTS)

  output_schema(**RuleTools::SAVED)

  class << self
    def call(server_context:, rules:)
      explaining_problems do
        app = rules_app(server_context)
        drafts = draft(rules, server_context)
        RuleChange.add(drafts, user: app.user, app_name: app.name) || refuse_invalid(drafts, app)
        answer_with(**describe_saved(drafts, app))
      end
    end
  end
end
