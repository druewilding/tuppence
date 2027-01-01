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

  output_schema(
    type: "object",
    properties: {
      rules: {
        type: "array",
        items: {
          type: "object",
          properties: {id: {type: "integer"}, **RuleTools::RULE},
          required: ["id", *RuleTools::RULE.keys.map(&:to_s)],
          additionalProperties: false
        }
      },
      payments_in_all: {type: "integer"},
      note: RuleTools::NOTE
    },
    required: %w[rules payments_in_all note],
    additionalProperties: false
  )

  class << self
    def call(server_context:, rules:)
      explaining_problems do
        app = rules_app(server_context)
        drafts = draft(rules, server_context)
        RuleChange.add(drafts, user: app.user, app_name: app.name) || refuse_invalid(drafts)
        found = CategorySorter.new(app.user, names: visible_payments(app).names).tally
        described = drafts.map { |rule| {id: rule.id, **describe_rule(rule, found[rule.id].size, app)} }
        answer_with(rules: described, payments_in_all: described.sum { |rule| rule[:payments] }, note: note(app))
      end
    end
  end
end
