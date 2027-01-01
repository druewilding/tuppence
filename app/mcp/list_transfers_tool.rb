# Lets AI apps see what looks like the owner moving money between their own accounts, and what they've said about it.
class ListTransfersTool < MCP::Tool
  extend TransferTools

  # How many pairs to show for each suggestion.
  PAIRS = 3

  tool_name "list_transfers"
  title "Transfers"
  description <<~TEXT.squish
    Lists payments that look like the owner moving money between their own accounts, which Tuppence is waiting for an answer about, along with what the owner has already said,
    and the accounts that Tuppence can't see.
    Use it when they ask about transfers, or when you're helping them sort payments, as a transfer isn't spending or income. Many things cost the same, so say why each one looks like a transfer, or why it doesn't.
    See every pair with preview_transfers, and answer with answer_transfers.
    If money left one account and arrived in another, but it isn't here, find both payments with find_payments and try those ids in preview_transfers.
    If only one side is ever here, it may be to or from an account that Tuppence can't see. Payments can be sorted into one of those with sort_payments or a rule, by its id. Only the owner can add one, on Tuppence's Transfers page.
  TEXT

  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema type: "object", properties: {}, additionalProperties: false

  output_schema(
    type: "object",
    properties: {
      suggestions: {
        type: "array",
        items: {
          type: "object",
          properties: {suggestion_id: {type: "string"}, **TransferTools::KIND},
          required: ["suggestion_id", *TransferTools::KIND.keys.map(&:to_s)],
          additionalProperties: false
        }
      },
      answered: {
        type: "array",
        items: {
          type: "object",
          properties: {
            from_account: {type: "string"},
            to_account: {type: "string"},
            transfer: {type: "boolean"},
            joined: {type: "integer", description: "How many transfers it has joined up"},
            answered_by: {type: ["string", "null"], description: "The app that answered, or null if the owner did"}
          },
          required: %w[from_account to_account transfer joined answered_by],
          additionalProperties: false
        }
      },
      unseen_accounts: {
        type: "array",
        description: "Accounts that Tuppence can't see, such as at another bank or someone else's",
        items: {
          type: "object",
          properties: {id: {type: "integer"}, name: {type: "string"}, payments: {type: "integer"}},
          required: %w[id name payments],
          additionalProperties: false
        }
      },
      note: TransferTools::NOTE
    },
    required: %w[suggestions answered unseen_accounts note],
    additionalProperties: false
  )

  class << self
    def call(server_context:)
      explaining_problems do
        app = transfers_app(server_context)
        names, accounts = visible_names(app), own_accounts(app.user)
        suggestions = TransferFinder.new(app.user).suggestions.map do |suggestion|
          {suggestion_id: suggestion_id(suggestion.key), **describe_kind(suggestion.key, suggestion.pairs, names, accounts, most: PAIRS)}
        end
        answer_with(suggestions:, answered: answered(app.user), unseen_accounts: unseen_accounts(app), note: note(suggestions))
      end
    end

    private

    def answered(user)
      joined = user.movements.where.not(transfer_rule_id: nil).group(:transfer_rule_id).count
      user.transfer_rules.includes(:from_account, :to_account, :transfer_change).order(:id).map do |rule|
        {from_account: HiddenNumbers.hide(rule.from_account.name), to_account: HiddenNumbers.hide(rule.to_account.name), transfer: rule.accepted,
         joined: joined.fetch(rule.id, 0), answered_by: rule.transfer_change&.app_name}
      end
    end

    def unseen_accounts(app)
      unseen = app.user.accounts.unseen.order(:id)
      payments = Entry.where(account: unseen).group(:account_id).count
      unseen.map { |account| {id: account.id, name: sorted_name(account, app), payments: payments.fetch(account.id, 0)} }
    end
  end
end
