# Lets AI apps see what putting payments in some categories would do, before they do it.
class PreviewSortingTool < MCP::Tool
  extend SortingTools

  tool_name "preview_sorting"
  title "Try out sorting payments"
  description <<~TEXT.squish
    Shows what putting single payments in some categories would do, without changing anything: where each one is now, who put it there, and where it would go.
    Use it when you have places to suggest for one-offs, before sort_payments, with ids from find_payments. Send them all at once, then show the owner the list and wait for their answer.
    Point out any that the owner sorted themselves. For somewhere they go back to, suggest a rule instead, with preview_rules.
    If you can't tell what a payment was, ask, and don't guess.
  TEXT

  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema(**SortingTools::CHOICES)
  output_schema(**SortingTools::ANSWER)

  class << self
    def call(server_context:, payments:)
      explaining_problems do
        app = sorting_app(server_context)
        answer_with(**describe_choices(read_choices(payments, app, server_context), app))
      end
    end
  end
end
