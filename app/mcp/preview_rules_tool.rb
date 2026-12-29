# Lets AI apps see what some rules would do, before adding them.
class PreviewRulesTool < MCP::Tool
  extend RuleTools

  # How many names to show for each rule.
  NAMES = 15

  tool_name "preview_rules"
  title "Try out rules"
  description <<~TEXT.squish
    Shows which payments some new rules would sort, without changing anything.
    Use it when you have rules to suggest, before add_rules. Send them all at once, then show the owner what they would do. Look out for names that don't belong.
    Words match from the start of a word. Capitals, spaces and punctuation don't matter, and neither do Danish letters that banks garble.
    If several rules fit a payment, the one with the longest words wins, so a rule that sorts nothing may have lost to another.
    Rules never change what the owner has sorted themselves. A rule for a spending category only sorts money out, and one for an income category only money in.
  TEXT

  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema(**RuleTools::DRAFTS)

  output_schema(
    type: "object",
    properties: {
      rules: {
        type: "array",
        items: {
          type: "object",
          properties: {
            **RuleTools::RULE,
            names: {
              type: "array",
              description: "Who those payments are to or from, with the most frequent first",
              items: {
                type: "object",
                properties: {
                  name: {type: ["string", "null"], description: "Null if it's hidden"},
                  payments: {type: "integer"},
                  smallest: ToolAnswers::AMOUNT,
                  largest: ToolAnswers::AMOUNT,
                  last_on: {type: "string", format: "date"}
                },
                required: %w[name payments smallest largest last_on],
                additionalProperties: false
              }
            },
            more_names: {type: "integer", description: "How many names were left out"}
          },
          required: [*RuleTools::RULE.keys.map(&:to_s), "names", "more_names"],
          additionalProperties: false
        }
      },
      payments_in_all: {type: "integer"}
    },
    required: %w[rules payments_in_all],
    additionalProperties: false
  )

  class << self
    def call(server_context:, rules:)
      explaining_problems do
        app = rules_app(server_context)
        drafts = draft(rules, app.user)
        found = RuleChange.preview(drafts, user: app.user) || refuse_invalid(drafts)
        answer_with(rules: drafts.zip(found).map { |rule, ids| describe(rule, ids, app) }, payments_in_all: found.sum(&:size))
      end
    end

    private

    def describe(rule, ids, app)
      payees = ids.empty? ? [] : PayeeSummary.new(app.user, among: app.user.movements.where(id: ids), show_names: app.sees_names?).payees
      names = payees.first(NAMES).map do |payee|
        {name: payee.name, payments: payee.count, smallest: amount(payee.smallest), largest: amount(payee.largest), last_on: payee.last_on.iso8601}
      end
      {**describe_rule(rule, ids.size), names:, more_names: payees.size - names.size}
    end
  end
end
