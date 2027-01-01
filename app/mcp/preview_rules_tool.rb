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
    A rule can be for a type of shop instead of words, which suits many small shops that the owner rarely goes back to. Any rule with words beats it.
    It only fits card payments at banks that say what type of shop it was.
    Rules never change what the owner has sorted themselves. A rule for a spending category sorts money out, and money in too unless you say not to, which comes off what was spent.
    One for an income category only sorts money in, and it wins over a spending one with the same words.
    One for an account that Tuppence can't see always sorts both ways, and makes those payments transfers.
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
                  name: {type: "string"},
                  direction: {type: "string", enum: %w[out in]},
                  payments: {type: "integer"},
                  smallest: ToolAnswers::AMOUNT,
                  largest: ToolAnswers::AMOUNT,
                  last_on: {type: "string", format: "date"}
                },
                required: %w[name direction payments smallest largest last_on],
                additionalProperties: false
              }
            },
            more_names: {type: "integer", description: "How many names were left out"}
          },
          required: [*RuleTools::RULE.keys.map(&:to_s), "names", "more_names"],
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
        visible = visible_payments(app)
        found = RuleChange.preview(drafts, user: app.user, names: visible.names) || refuse_invalid(drafts)
        answer_with(rules: drafts.zip(found).map { |rule, ids| describe(rule, ids, visible, app) }, payments_in_all: found.sum(&:size), note: note(app))
      end
    end

    private

    def describe(rule, ids, visible, app)
      payees = visible.payees_of(ids.to_set)
      names = payees.first(NAMES).map do |payee|
        {name: payee.name, direction: payee.direction, payments: payee.count, smallest: amount(payee.smallest), largest: amount(payee.largest), last_on: payee.last_on.iso8601}
      end
      {**describe_rule(rule, ids.size, app), names:, more_names: payees.size - names.size}
    end
  end
end
