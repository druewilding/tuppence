# What's safe to spend, as AI apps are told it. The sums are in SafeToSpend. What the owner has called the things in their plan
# is left out, as that can be someone's name.
module SafeToSpendAnswer
  include ToolAnswers

  NO_PLAN = "The owner has no plan until payday at the moment, so Tuppence can't say what's safe to spend. These are only balances: " \
    "don't call them safe to spend."
  LAST_DAY = "The plan ends today, so it's time for a new one once their pay is here."
  # Anything Tuppence hears about after that comes off the new plan.
  ASK_FIRST = "Before a new plan is made, ask whether they've paid for anything in the last few days that Tuppence hasn't seen, as it has to be one of their expected payments first, with the day they paid."
  MAY_PLAN = "Offer to make one with start_plan, after checking the accounts and the payday in suggested_plan with them."
  MAY_NOT_PLAN = "They can make one on Tuppence's Plan page."

  ONCE_IT_ARRIVES = ToolAnswers::AMOUNT.merge(description: "What's safe to spend once still_to_arrive is here, which is what the Plan page says is spare. Less than zero if the plan is short").freeze

  OVER = ToolAnswers::AMOUNT.merge(description: "How much more than planned has been spent").freeze

  SPENT = ToolAnswers::AMOUNT.merge(description: "What the owner has spent, or is about to, that hasn't left yet. The other amounts allow for it. Left out if there's nothing, or the owner hasn't let you see it").freeze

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
      expected_payments: {
        type: "object",
        description: "Payments the owner has said are coming, in every account. Left out if there aren't any",
        properties: {
          waiting: {type: "integer"},
          may_have_arrived: {type: "integer", description: "How many could be a payment that's here, so they need checking"}
        },
        required: %w[waiting may_have_arrived],
        additionalProperties: false
      },
      totals: {
        type: "array",
        description: "The accounts in the plan together, one for each currency",
        items: {
          type: "object",
          properties: {
            safe_to_spend: ToolAnswers::AMOUNT,
            spent_but_not_arrived: SPENT,
            still_to_arrive: ToolAnswers::AMOUNT,
            once_it_arrives: ONCE_IT_ARRIVES,
            everyday_categories: {
              type: "array",
              description: "Each category for everyday spending, with every account in this currency added together",
              items: {
                type: "object",
                properties: {
                  name: {type: "string"},
                  left: ToolAnswers::AMOUNT.merge(description: "What's left until payday"),
                  over: OVER,
                  per_week: ToolAnswers::AMOUNT.merge(description: "What's left, spread evenly over the days until payday. All of it if payday is less than a week away")
                },
                required: %w[name left over per_week],
                additionalProperties: false
              }
            }
          },
          required: %w[safe_to_spend still_to_arrive once_it_arrives everyday_categories],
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
            spent_but_not_arrived: SPENT,
            checked_on: {type: "string", format: "date", description: "When Tuppence last asked its bank, or was given the newest file from it. Left out if the owner adds its payments by hand"},
            latest_payment_on: {type: "string", format: "date", description: "The latest payment from its bank. It can be long ago in a quiet account that's up to date"},
            safe_to_spend: ToolAnswers::AMOUNT.merge(description: "What's spare now, before still_to_arrive is here. Never less than zero"),
            plan_status: {type: "string", enum: %w[fits waiting short], description: "'waiting' isn't a problem: the plan fits, but nothing's spare until still_to_arrive is here. 'short' is when the plan needs more than there'll be"},
            short_by: ToolAnswers::AMOUNT.merge(description: "How much more the plan needs. Only there if it's short"),
            runs_short: {
              type: "object",
              description: "Only there if this account runs out before payday, going by the days things are due, even if the plan fits. Everyday spending comes on top, and anything in the plan without a day isn't counted",
              properties: {
                on: {type: "string", format: "date", description: "The first day there isn't enough, so money has to be there before it"},
                by: ToolAnswers::AMOUNT.merge(description: "How much is missing that day"),
                worst_on: {type: "string", format: "date", description: "The day it's short by the most, which can be the same one"},
                worst_by: ToolAnswers::AMOUNT.merge(description: "How much is missing by then, so it's what has to be moved there altogether if nothing in the plan comes sooner"),
                may_come_too_late: ToolAnswers::AMOUNT.merge(description: "What the plan expects to arrive, but that's late, has no day or comes too late"),
                enough_if_in_time: {type: "boolean", description: "Whether getting may_come_too_late there before that first day is enough. If not, other money has to be moved there too"}
              },
              required: %w[on by worst_on worst_by may_come_too_late enough_if_in_time],
              additionalProperties: false
            },
            still_to_pay: ToolAnswers::AMOUNT.merge(description: "Regular payments, transfers and other things in the plan"),
            for_everyday_spending: ToolAnswers::AMOUNT,
            put_aside: ToolAnswers::AMOUNT.merge(description: "Savings, the unexpected, a buffer and what's in the owner's buckets"),
            still_to_arrive: ToolAnswers::AMOUNT,
            once_it_arrives: ONCE_IT_ARRIVES,
            everyday_categories: {
              type: "array",
              items: {
                type: "object",
                properties: {
                  name: {type: "string"},
                  left: ToolAnswers::AMOUNT,
                  over: OVER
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

  class UnknownAccount < StandardError; end

  private

  # `may_plan` is whether the owner lets the app make plans, `may_expect` whether it may see the payments they're expecting, and `only` the accounts to answer for, if not all of them.
  def safe_to_spend_answer(app, may_plan:, may_expect:, only: nil)
    user = app.user
    safe = SafeToSpend.new(user, only:, expected_days: may_expect)
    plan = safe.plan
    answer = {today: Date.current.iso8601}
    answer[:plan] = describe_plan(plan) if plan
    if plan.nil? || plan.last_day?
      start = Plan.suggested_start(user)
      answer[:suggested_plan] = {accounts: start.accounts.map { |account| HiddenNumbers.hide(account.name) }, until: start.ends_on.iso8601}
      answer[:note] = [plan ? LAST_DAY : NO_PLAN, may_plan ? MAY_PLAN : MAY_NOT_PLAN, (ASK_FIRST if user.plan_to_follow)].compact.join(" ")
    end
    answer_with(
      **answer,
      **(may_expect ? waiting_payments(app) : {}),
      totals: safe.totals.map { |total| describe_total(total, may_expect:) },
      accounts: safe.lines.map { |line| describe(line, may_expect:) }
    )
  end

  def describe_plan(plan) = {until: plan.ends_on.iso8601, days_left: plan.days_left, page: "#{Rails.configuration.x.root_url}/plans/#{plan.id}"}

  # The open accounts with these names, or with part of one if only one account fits, as people say "Lunar" for "Lunar: Spending". Compares
  # what apps are shown.
  def find_accounts(user, names)
    accounts = user.accounts.money.active.to_a
    names.map do |name|
      fitting = called(name, accounts) { |account| HiddenNumbers.hide(account.name) }
      raise UnknownAccount, "Nothing was done, because there's no open account called “#{name}”." if fitting.empty?
      raise UnknownAccount, "Nothing was done, because more than one account looks like “#{name}”: #{fitting.map { |account| HiddenNumbers.hide(account.name) }.sort.to_sentence}. The owner can see them on Tuppence's Plan page." if fitting.many?

      fitting.first
    end
  end

  def waiting_payments(app)
    waiting = app.user.expected_payments.waiting.includes(:account).to_a
    return {} if waiting.empty?

    finder = ExpectedPaymentFinder.new(app.user)
    {expected_payments: {waiting: waiting.size, may_have_arrived: waiting.count { |expected| finder.maybe(expected, app:).any? }}}
  end

  def spent(money, may_expect:) = (money.zero? || !may_expect) ? {} : {spent_but_not_arrived: amount(money)}

  # Without what's due, as its name can be someone's. SafeToSpend leaves out the days of expected payments if the app may not see those.
  def runs_short(short)
    return {} unless short

    {runs_short: {on: short.date.iso8601, by: amount(short.money), worst_on: short.worst_on.iso8601, worst_by: amount(short.worst), may_come_too_late: amount(short.waiting), enough_if_in_time: short.waiting_is_enough?}}
  end

  def describe_total(total, may_expect:)
    {
      safe_to_spend: amount(total.amount), **spent(total.expected, may_expect:), still_to_arrive: amount(total.arriving), once_it_arrives: amount(total.once_arrived),
      everyday_categories: total.pots.map { |pot| {name: HiddenNumbers.hide(pot.name), left: amount(pot.left), over: amount(pot.over), per_week: amount(pot.per_week)} }
    }
  end

  def describe(line, may_expect:)
    about = {name: HiddenNumbers.hide(line.account.name), kind: line.account.kind, balance: amount(line.balance), **spent(line.expected, may_expect:), checked_on: line.checked_on&.iso8601, latest_payment_on: line.latest_payment_on&.iso8601}.compact
    return about unless line.planned?

    about.merge(
      safe_to_spend: amount(line.amount), plan_status: line.status, **(line.short_by ? {short_by: amount(line.short_by)} : {}), **runs_short(line.ahead),
      still_to_pay: amount(line.pay), for_everyday_spending: amount(line.everyday), put_aside: amount(line.aside),
      still_to_arrive: amount(line.arriving), once_it_arrives: amount(line.once_arrived),
      everyday_categories: line.pots.map { |pot| {name: HiddenNumbers.hide(pot.name), left: amount(pot.left), over: amount(pot.over)} }
    )
  end
end
