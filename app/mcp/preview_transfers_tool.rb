# Lets AI apps see exactly which payments would be joined up as transfers, before they say so.
class PreviewTransfersTool < MCP::Tool
  extend TransferTools

  # How many pairs to show for each answer.
  PAIRS = 50

  tool_name "preview_transfers"
  title "Try out transfers"
  description <<~TEXT.squish
    Shows exactly which payments would be joined up if some of them are transfers between the owner's accounts, or left alone if they aren't, without changing anything.
    Use it when you think some are, before answer_transfers. Send all the answers at once, then tell the owner what would be joined, and that new ones like them will be too, and wait for their answer.
    It can also try two payments that Tuppence hasn't suggested, such as money that changed currency only once or twice. Others with the same names then count as the same kind, so look at every pair.
  TEXT

  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema(**TransferTools::ANSWERS)
  output_schema(**TransferTools::ANSWERED)

  class << self
    def call(server_context:, answers:)
      explaining_problems do
        app = transfers_app(server_context)
        wanted = read_answers(answers, app.user)
        found = TransferChange.preview(app.user, wanted)
        check_pairs(answers, found, app.user)
        answer_with(**describe_answers(wanted, found, app))
      end
    end
  end
end
