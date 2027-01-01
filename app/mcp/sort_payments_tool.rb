# Lets AI apps put single payments in categories, if the owner has said they may.
class SortPaymentsTool < MCP::Tool
  extend SortingTools

  tool_name "sort_payments"
  title "Sort payments"
  description <<~TEXT.squish
    Puts single payments in the owner's categories. Rules won't change them after that.
    Use it when the owner has seen what would happen, from preview_sorting, and said yes, or when they've told you exactly which payment goes where.
    Send them all at once: if one has a problem, none are changed. The owner can undo each batch on Tuppence's To sort page.
  TEXT

  annotations read_only_hint: false, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema(**SortingTools::CHOICES)
  output_schema(**SortingTools::ANSWER)

  class << self
    def call(server_context:, payments:)
      explaining_problems do
        app = sorting_app(server_context)
        choices = read_choices(payments, app, server_context)
        answer = describe_choices(choices, app)
        SortingChange.make(app, choices.to_h { |payment, category| [payment.movement_id, category] })
        answer_with(**answer)
      end
    end
  end
end
