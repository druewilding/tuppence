# Lets AI apps remove the owner's rules, if the owner has said they may.
class RemoveRulesTool < MCP::Tool
  extend RuleTools

  tool_name "remove_rules"
  title "Remove rules"
  description <<~TEXT.squish
    Removes some of the owner's rules for sorting payments. What they had sorted goes to the next rule that fits, or becomes uncategorised.
    Use it when the owner has asked for those rules to go. To change a rule, remove it and add another.
    The owner can undo it on Tuppence's Rules page.
  TEXT

  annotations read_only_hint: false, destructive_hint: true, idempotent_hint: false, open_world_hint: false

  input_schema(
    type: "object",
    properties: {
      ids: {type: "array", minItems: 1, maxItems: RuleChange::MOST, items: {type: "integer"}, description: "The ids of the rules, from list_rules"}
    },
    required: %w[ids],
    additionalProperties: false
  )

  output_schema(
    type: "object",
    properties: {removed: {type: "array", items: {type: "string"}, description: "The words of each rule that was removed, or its type of shop"}},
    required: %w[removed],
    additionalProperties: false
  )

  class << self
    def call(server_context:, ids:)
      explaining_problems do
        app = rules_app(server_context)
        ids = ids.uniq
        rules = app.user.category_rules.where(id: ids).includes(:category).to_a
        missing = ids - rules.map(&:id)
        raise RuleTools::BadRules, "Nothing was removed, because there's no rule with the id #{missing.to_sentence}. Use list_rules to see them." if missing.any?

        RuleChange.remove(rules, user: app.user, app_name: app.name)
        answer_with(removed: rules.map { |rule| shown_words(rule, app) || rule.title })
      end
    end
  end
end
