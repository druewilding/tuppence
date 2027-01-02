# Lets AI apps ask what's safe to spend.
class SafeToSpendTool < MCP::Tool
  extend SafeToSpendAnswer

  tool_name "safe_to_spend"
  title "Safe to spend"
  description <<~TEXT.squish
    Says how much money Tuppence's owner can spend until payday, from each account in their plan and altogether in each currency.
    Use it when they ask what's safe to spend, what they have left, or whether they can afford something.
    safe_to_spend is what's spare for anything extra: the balance without what's still to be paid, what's for everyday spending, what's put aside and what's spent but hasn't left the account yet, or nothing if that's below zero.
    To say whether they can afford something everyday, such as a meal out, look at what's left in that category of everyday_categories first: in totals for every account together, or in accounts for each one. They can spend that even if safe_to_spend is nothing, as long as the balance covers it.
    If they ask about this week, use per_week, which spreads what's left evenly until payday. They can spend more than that in one week, but it leaves less for the others.
    still_to_arrive isn't in safe_to_spend, so mention it separately. If plan_status is waiting, the plan fits and there's nothing to worry about: say what's spare once that money is here. If it's short, the plan doesn't fit, so say by how much.
    If an account has runs_short, always say so, whatever they asked, as a payment could fail: say by which day money has to be there and how much. It can happen even if plan_status is fits or waiting. You can't move money, so they have to.
    spent_but_not_arrived is what the owner has said they've spent. It's still in the balance, but every other amount already allows for it, so never take it off again.
    If expected_payments says that some may have arrived, look at list_expected_payments.
    Payments after checked_on may be missing, so say so if that's more than a few days ago.
    An account without safe_to_spend isn't in the plan: say what's in it, but not that it's safe to spend.
    If they only want one currency or some accounts, or have said which country they're in, ask for only those and leave the rest out of your answer.
    Never add currencies together or convert between them.
  TEXT

  # It only reads, and only from Tuppence.
  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema(
    type: "object",
    properties: {
      currency: {type: "string", enum: Money::DECIMAL_PLACES.keys, description: "Only answers for accounts in this currency, such as DKK while they're in Denmark. Leave it out for all of them"},
      accounts: {type: "array", minItems: 1, maxItems: 100, items: {type: "string"}, description: "Only answers for the accounts with these names. Part of a name is enough if only one account has it. Leave it out for all of them"}
    },
    additionalProperties: false
  )

  output_schema(**SafeToSpendAnswer::SCHEMA)

  class << self
    def call(server_context:, currency: nil, accounts: nil)
      app = connected_app(server_context)
      user = app.user
      only = accounts ? find_accounts(user, accounts) : user.accounts.money.active.to_a
      only = only.select { |account| account.currency == currency } if currency
      return problem("None of those accounts are open and in #{currency}.") if currency && only.empty?

      safe_to_spend_answer(app, only:, may_plan: server_context.auth_info.scope?(McpEndpoint::PLANS_SCOPE), may_expect: server_context.auth_info.scope?(McpEndpoint::EXPECTED_SCOPE))
    rescue SafeToSpendAnswer::UnknownAccount => error
      problem(error.message)
    end
  end
end
