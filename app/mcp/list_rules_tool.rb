# Lets AI apps see the owner's rules for sorting payments.
class ListRulesTool < MCP::Tool
  extend RuleTools

  MOST = 200

  tool_name "list_rules"
  title "Rules"
  description <<~TEXT.squish
    Lists the owner's rules for sorting payments into categories, such as "anything from Example Supermarket is Groceries" or "any restaurant is Eating out".
    Use it when they ask about their rules, and before you add, change or remove any.
    There can be hundreds, so if you're after some of them, give words, a category or the ids, which find_payments has for each payment that a rule sorted.
  TEXT

  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema(
    type: "object",
    properties: {
      words: {type: "string", minLength: 1, maxLength: 100, description: "Words, or parts of them, that are all in the rule's own words, or in the name of its type of shop"},
      category: {type: "string", description: "The name of the category they're for, or part of it"},
      ids: {type: "array", minItems: 1, maxItems: MOST, items: {type: "integer"}, description: "Only the rules with these ids"},
      limit: {type: "integer", minimum: 1, maximum: MOST, description: "How many rules to list. 100 if left out"},
      offset: {type: "integer", minimum: 0, description: "How many rules to skip, to carry on from an earlier answer"}
    },
    additionalProperties: false
  )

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
            added_by: {type: ["string", "null"], description: "The app that added it or last changed it, or null if that was the owner"}
          },
          required: ["id", *RuleTools::RULE.keys.map(&:to_s), "added_by"],
          additionalProperties: false
        }
      },
      rules_in_all: {type: "integer", description: "How many fit what you asked for"},
      next_offset: {type: ["integer", "null"], description: "The offset for the next part, or null if this is the end"},
      note: RuleTools::NOTE
    },
    required: %w[rules rules_in_all next_offset note],
    additionalProperties: false
  )

  class << self
    def call(server_context:, words: nil, category: nil, ids: nil, limit: 100, offset: 0)
      explaining_problems do
        app = rules_app(server_context)
        rules = app.user.category_rules.includes(:category, :rule_change).order(:id)
        rules = rules.where(id: ids) if ids
        rules = rules.where(category: categories_called(category, app)) if category
        rules = rules.to_a
        rules = with_words(rules, words, app) if words
        found = CategorySorter.new(app.user, names: visible_payments(app).names).tally
        answer_with(
          rules: rules.drop(offset).first(limit).map { |rule| {id: rule.id, **describe_rule(rule, found[rule.id].size, app), added_by: rule.rule_change&.app_name} },
          rules_in_all: rules.size,
          next_offset: (offset + limit if offset + limit < rules.size),
          note: note(app)
        )
      end
    end

    private

    def categories_called(name, app)
      called(name, [*app.user.accounts.categories, *app.user.accounts.unseen]) { |category| sorted_name(category, app) }.presence ||
        raise(RuleTools::BadRules, "There's no category called “#{name}”. Use list_categories to see them.")
    end

    # Only looks at what the app is shown, or it could guess the words that are hidden.
    def with_words(rules, words, app)
      patterns = Spelling.patterns(words)
      rules.select { |rule| !words_hidden?(rule, app) && Spelling.says?(shown_words(rule, app) || rule.title, patterns) }
    end
  end
end
