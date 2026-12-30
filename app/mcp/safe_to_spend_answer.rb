# What's safe to spend, as AI apps are told it. The sums are in SafeToSpend. What the owner has called the things in their plan
# is left out, as that can be someone's name.
module SafeToSpendAnswer
  include ToolAnswers

  NO_PLAN = "The owner has no plan until payday at the moment, so Tuppence can't say what's safe to spend. These are only balances: " \
    "don't call them safe to spend."
  LAST_DAY = "The plan ends today, so it's time for a new one."
  MAY_PLAN = "Offer to make one with start_plan, after checking the accounts and the payday in suggested_plan with them."
  MAY_NOT_PLAN = "They can make one on Tuppence's Plan page."

  SCHEMA = {
    type: "object",
    properties: {
      today: {type: "string", format: "date"},
      plan: {
        type: "object",
        description: "Left out if there's no plan at the moment",
        properties: {
          until: {type: "string", format: "date", description: "The next payday"},
          days_left: {type: "integer", description: "Counting today and payday itself"},
          page: {type: "string", description: "Where the owner can see and change it"}
        },
        required: %w[until days_left page],
        additionalProperties: false
      },
      suggested_plan: {
        type: "object",
        description: "What to suggest for a new plan, if it's time for one. No accounts means that the owner has to choose",
        properties: {
          accounts: {type: "array", items: {type: "string"}},
          until: {type: "string", format: "date", description: "When Tuppence thinks the next payday is"}
        },
        required: %w[accounts until],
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
  }.freeze

  private

  # `may_plan` is whether the owner lets the app make plans.
  def safe_to_spend_answer(user, may_plan:)
    safe = SafeToSpend.new(user)
    plan = safe.plan
    answer = {today: Date.current.iso8601}
    answer[:plan] = {until: plan.ends_on.iso8601, days_left: plan.days_left, page: "#{Rails.configuration.x.root_url}/plans/#{plan.id}"} if plan
    if plan.nil? || plan.last_day?
      start = Plan.suggested_start(user)
      answer[:suggested_plan] = {accounts: start.accounts.map { |account| HiddenNumbers.hide(account.name) }, until: start.ends_on.iso8601}
      answer[:note] = [plan ? LAST_DAY : NO_PLAN, may_plan ? MAY_PLAN : MAY_NOT_PLAN].join(" ")
    end
    answer_with(
      **answer,
      totals: safe.totals.map { |total| {safe_to_spend: amount(total.amount), still_to_arrive: amount(total.arriving)} },
      accounts: safe.lines.map { |line| describe(line) }
    )
  end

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
