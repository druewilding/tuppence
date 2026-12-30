# Lets AI apps ask what's safe to spend. The sums are in SafeToSpend. What the owner has called the things in their plan stays
# here, as that can be someone's name.
class SafeToSpendTool < MCP::Tool
  extend ToolAnswers

  NO_PLAN = "The owner has no plan until payday at the moment, so Tuppence can't say what's safe to spend. These are only balances: " \
    "don't call them safe to spend. They can make a plan on Tuppence's Plan page."

  tool_name "safe_to_spend"
  title "Safe to spend"
  description <<~TEXT.squish
    Says how much money Tuppence's owner can spend until payday, from each account in their plan and altogether in each currency.
    Use it when they ask what's safe to spend, what they have left, or whether they can afford something.
    safe_to_spend is the balance without what's still to be paid, what's for everyday spending and what's put aside.
    To say whether they can afford something everyday, such as a meal out, look at what's left in that category of everyday_categories first.
    still_to_arrive isn't in safe_to_spend, so mention it separately. The Plan page counts it, so what's left there can be more.
    Payments after known_until may be missing, so say so if that's more than a few days ago.
    An account without safe_to_spend isn't in the plan: say what's in it, but not that it's safe to spend.
    Never add currencies together or convert between them.
  TEXT

  # It only reads, and only from Tuppence.
  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema type: "object", properties: {}, additionalProperties: false

  output_schema(
    type: "object",
    properties: {
      today: {type: "string", format: "date"},
      plan: {
        type: "object",
        description: "Left out if there's no plan at the moment",
        properties: {
          until: {type: "string", format: "date", description: "The next payday"},
          days_left: {type: "integer", description: "Counting today and payday itself"}
        },
        required: %w[until days_left],
        additionalProperties: false
      },
      note: {type: "string"},
      totals: {
        type: "array",
        description: "The accounts in the plan together, one for each currency",
        items: {
          type: "object",
          properties: {safe_to_spend: ToolAnswers::AMOUNT, still_to_arrive: ToolAnswers::AMOUNT},
          required: %w[safe_to_spend still_to_arrive],
          additionalProperties: false
        }
      },
      accounts: {
        type: "array",
        items: {
          type: "object",
          properties: {
            name: {type: "string"},
            kind: {type: "string", enum: Account::MONEY_KINDS.keys},
            balance: ToolAnswers::AMOUNT,
            known_until: {type: "string", format: "date", description: "The last day its bank or a file has told Tuppence about. Left out if the owner adds its payments by hand"},
            safe_to_spend: ToolAnswers::AMOUNT.merge(description: "Less than zero if the plan doesn't fit"),
            still_to_pay: ToolAnswers::AMOUNT.merge(description: "Regular payments, transfers and other things in the plan"),
            for_everyday_spending: ToolAnswers::AMOUNT,
            put_aside: ToolAnswers::AMOUNT.merge(description: "Savings, the unexpected and a buffer"),
            still_to_arrive: ToolAnswers::AMOUNT,
            everyday_categories: {
              type: "array",
              items: {
                type: "object",
                properties: {
                  name: {type: "string"},
                  left: ToolAnswers::AMOUNT,
                  over: ToolAnswers::AMOUNT.merge(description: "How much more than planned has been spent")
                },
                required: %w[name left over],
                additionalProperties: false
              }
            }
          },
          required: %w[name kind balance],
          additionalProperties: false
        }
      }
    },
    required: %w[today totals accounts],
    additionalProperties: false
  )

  class << self
    def call(server_context:)
      safe = SafeToSpend.new(connected_app(server_context).user)
      plan = safe.plan
      answer_with(
        today: Date.current.iso8601,
        **(plan ? {plan: {until: plan.ends_on.iso8601, days_left: plan.days_left}} : {note: NO_PLAN}),
        totals: safe.totals.map { |total| {safe_to_spend: amount(total.amount), still_to_arrive: amount(total.arriving)} },
        accounts: safe.lines.map { |line| describe(line) }
      )
    end

    private

    def describe(line)
      about = {name: HiddenNumbers.hide(line.account.name), kind: line.account.kind, balance: amount(line.balance), known_until: line.known_until&.iso8601}.compact
      return about unless line.planned?

      about.merge(
        safe_to_spend: amount(line.amount), still_to_pay: amount(line.pay), for_everyday_spending: amount(line.everyday), put_aside: amount(line.aside),
        still_to_arrive: amount(line.arriving),
        everyday_categories: line.pots.map { |pot| {name: HiddenNumbers.hide(pot.name), left: amount(pot.left), over: amount(pot.over)} }
      )
    end
  end
end
