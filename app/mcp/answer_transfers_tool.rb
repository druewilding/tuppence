# Lets AI apps say which payments are transfers between the owner's accounts, if the owner has said they may.
class AnswerTransfersTool < MCP::Tool
  extend TransferTools

  tool_name "answer_transfers"
  title "Say what's a transfer"
  description <<~TEXT.squish
    Says which payments are the owner moving money between their own accounts. Tuppence joins them up, so they don't count as spending or income, and does the same with new ones like them.
    No money moves, and no balance changes. It can also say that some aren't transfers, so that Tuppence stops asking.
    Use it when the owner has seen what would be joined, from preview_transfers, and said yes. Send all the answers at once: if one has a problem, nothing is changed.
    The owner can undo each batch on Tuppence's Transfers page.
  TEXT

  annotations read_only_hint: false, destructive_hint: false, idempotent_hint: false, open_world_hint: false

  input_schema(**TransferTools::ANSWERS)
  output_schema(**TransferTools::ANSWERED)

  class << self
    def call(server_context:, answers:)
      explaining_problems do
        app = transfers_app(server_context)
        # All at once, so that nothing else can change a payment after this has said what will be joined.
        app.user.with_lock do
          wanted = read_answers(answers, app.user)
          found = TransferChange.preview(app.user, wanted)
          check_pairs(answers, found, app.user)
          # The names are only there until they're joined up.
          answer = describe_answers(wanted, found, app)
          TransferChange.make(app, wanted)
          answer_with(**answer)
        end
      end
    end
  end
end
