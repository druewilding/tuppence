# What the tools for the plan the owner is using have in common. The sums are in Plan and PlanProgress, and PlanChange does the changing.
module PlanTools
  include SafeToSpendAnswer

  NOT_ALLOWED = "The owner hasn't let you see or change what's in their plan. They can do it on Tuppence's Plan page. If they'd like you to do it, " \
    "they need to disconnect you from Tuppence, connect you again, and leave the box about changing their plan ticked when Tuppence asks."
  NO_CURRENT_PLAN = "The owner has no plan until payday at the moment, so there's nothing to show or change. See safe_to_spend for how to make one."

  ITEM = {
    type: "object",
    properties: {
      id: {type: "integer"},
      name: {type: "string"},
      kind: {type: "string", enum: PlanLine::KINDS.keys, description: "'bill' is a regular payment, 'transfer' and 'other' are paid too, 'category' is for everyday spending in that category, 'bucket' goes into one of the owner's buckets, where it builds up past payday, and 'savings', 'unexpected' and 'buffer' are put aside"},
      account: {type: "string", description: "Where the money leaves, or arrives if the amount is less than zero"},
      to_account: {type: ["string", "null"], description: "The owner's account it goes to, if that's in the plan too"},
      amount: ToolAnswers::AMOUNT.merge(description: "How much is planned, each time. Less than zero is money coming in"),
      times: {type: "integer", description: "How many times it's paid until payday"},
      arriving: {anyOf: [ToolAnswers::AMOUNT, {type: "null"}], description: "What reaches to_account each time, if that has another currency"},
      due_on: {type: ["string", "null"], format: "date"},
      used: ToolAnswers::AMOUNT.merge(description: "How much of it has been paid or spent so far"),
      left: ToolAnswers::AMOUNT.merge(description: "What the plan still keeps for it"),
      done: {type: "boolean"}
    },
    required: %w[id name kind account to_account amount times arriving due_on used left done],
    additionalProperties: false
  }.freeze

  SCHEMA = {
    type: "object",
    properties: {
      plan: SafeToSpendAnswer::SCHEMA.dig(:properties, :plan).except(:description),
      accounts: {
        type: "array",
        items: {
          type: "object",
          properties: {
            name: {type: "string"},
            left: ToolAnswers::AMOUNT.merge(description: "What the plan leaves by payday, for nothing in particular. The owner sees it as 'spare'. Less than zero if it doesn't fit. Some of it may not have arrived yet, so use safe_to_spend for what can be spent now")
          },
          required: %w[name left],
          additionalProperties: false
        }
      },
      items: {type: "array", items: ITEM}
    },
    required: %w[plan accounts items],
    additionalProperties: false
  }.freeze

  # What a bucket is called for an app that may not see them.
  SOME_BUCKET = "A bucket"

  class NotAllowed < StandardError; end
  class BadChange < StandardError; end

  private

  def planning_app(server_context)
    raise NotAllowed, NOT_ALLOWED unless server_context.auth_info.scope?(McpEndpoint::CHANGE_PLANS_SCOPE)

    connected_app(server_context)
  end

  def explaining_problems
    yield
  rescue NotAllowed, BadChange, SafeToSpendAnswer::UnknownAccount, ToolAnswers::BadDate => error
    problem(error.message)
  rescue ActiveRecord::StatementTimeout
    problem(ToolAnswers::BUSY)
  end

  def current_plan(user) = user.current_plan || raise(BadChange, NO_CURRENT_PLAN)

  # Buckets have a permission of their own.
  def may_see_buckets?(server_context) = server_context.auth_info.scope?(McpEndpoint::BUCKETS_SCOPE)

  def plan_answer(plan, buckets:)
    answer_with(
      plan: describe_plan(plan),
      accounts: plan.ordered_accounts.map { |account| {name: HiddenNumbers.hide(account.name), left: amount(plan.left(account))} },
      items: plan.saved_lines.map { |line| describe_line(line, plan.progress.leaving(line), buckets:) }
    )
  end

  def describe_line(line, done, buckets:)
    {
      id: line.id, name: (line.kind == "bucket" && !buckets) ? SOME_BUCKET : HiddenNumbers.hide(line.name), kind: line.kind, account: HiddenNumbers.hide(line.account.name),
      to_account: (HiddenNumbers.hide(line.to_account.name) if line.to_account), amount: amount(line.money), times: line.times,
      arriving: (amount(line.arriving_money) if line.exchange?), due_on: line.due_on&.iso8601,
      used: amount(done.used), left: amount(done.still), done: done.finished?
    }
  end
end
