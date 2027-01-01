# What the tools for the owner's buckets have in common. The sums are in BucketMoney and BucketSaving, and BucketChange does the changing.
module BucketTools
  include SafeToSpendAnswer

  NOT_ALLOWED = "The owner hasn't let you look after their buckets. They can do it on Tuppence's Buckets page. If they'd like you to do it, " \
    "they need to disconnect you from Tuppence, connect you again, and leave the box about buckets ticked when Tuppence asks."

  PLACE = {
    type: "object",
    properties: {account: {type: "string"}, amount: ToolAnswers::AMOUNT},
    required: %w[account amount],
    additionalProperties: false
  }.freeze

  SCHEMA = {
    type: "object",
    properties: {
      buckets: {
        type: "array",
        items: {
          type: "object",
          properties: {
            id: {type: "integer"},
            name: {type: "string"},
            emoji: {type: "string"},
            totals: {type: "array", items: ToolAnswers::AMOUNT, description: "What's in it, with one amount for each currency. None if it's empty"},
            goal: {
              type: "object",
              description: "How much the owner would like to have in it. Left out if they haven't said",
              properties: {
                amount: ToolAnswers::AMOUNT,
                saved: ToolAnswers::AMOUNT.merge(description: "What counts towards it, which is only what's in the same currency"),
                still_to_save: ToolAnswers::AMOUNT,
                percent: {type: "integer", description: "How full the bucket is, rounded down"}
              },
              required: %w[amount saved still_to_save percent],
              additionalProperties: false
            },
            in_accounts: {type: "array", items: PLACE, description: "Where that is"},
            monthly: {type: "array", items: PLACE, description: "What each new plan puts in, for each month it lasts"},
            page: {type: "string", description: "Where the owner can see and change it"}
          },
          required: %w[id name emoji totals in_accounts monthly page],
          additionalProperties: false
        }
      },
      accounts: {
        type: "array",
        description: "The owner's open accounts",
        items: {
          type: "object",
          properties: {
            name: {type: "string"},
            not_in_buckets: ToolAnswers::AMOUNT.merge(description: "What could go in a bucket: what's there now that isn't in one or about to leave. The plan may still need it. Less than zero if the buckets say more than there is, as when the owner has spent some and not taken it out yet"),
            spare_in_plan: ToolAnswers::AMOUNT.merge(description: "What the plan leaves by payday, without what's in buckets. Left out if the account isn't in a plan")
          },
          required: %w[name not_in_buckets],
          additionalProperties: false
        }
      }
    },
    required: %w[buckets accounts],
    additionalProperties: false
  }.freeze

  class NotAllowed < StandardError; end
  class BadChange < StandardError; end

  private

  def bucket_app(server_context)
    raise NotAllowed, NOT_ALLOWED unless server_context.auth_info.scope?(McpEndpoint::BUCKETS_SCOPE)

    connected_app(server_context)
  end

  def explaining_problems
    yield
  rescue NotAllowed, BadChange, SafeToSpendAnswer::UnknownAccount, ToolAnswers::BadDate => error
    problem(error.message)
  rescue ActiveRecord::StatementTimeout
    problem(ToolAnswers::BUSY)
  end

  def buckets_answer(user)
    money = BucketMoney.new(user)
    plan = user.current_plan
    answer_with(
      buckets: money.buckets.map { |bucket| describe_bucket(bucket, money) },
      accounts: user.accounts.money.active.order(:name).map do |account|
        {name: HiddenNumbers.hide(account.name), not_in_buckets: amount(money.free(account)), **(plan&.ordered_accounts&.include?(account) ? {spare_in_plan: amount(plan.left(account))} : {})}
      end
    )
  end

  def describe_bucket(bucket, money)
    {
      id: bucket.id, name: HiddenNumbers.hide(bucket.name), emoji: bucket.shown_emoji, totals: money.totals(bucket).map { |total| amount(total) },
      **describe_goal(money.progress(bucket)),
      in_accounts: money.accounts(bucket).map { |account| describe_place(account, money.in_account(bucket, account)) },
      monthly: bucket.amounts.map { |some| describe_place(some.account, some.money) },
      page: "#{Rails.configuration.x.root_url}/buckets/#{bucket.id}"
    }
  end

  def describe_goal(progress)
    return {} unless progress

    {goal: {amount: amount(progress.goal), saved: amount(progress.saved), still_to_save: amount(progress.still_to_save), percent: progress.percent}}
  end

  def describe_place(account, money) = {account: HiddenNumbers.hide(account.name), amount: amount(money)}
end
