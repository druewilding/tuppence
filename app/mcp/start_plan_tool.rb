# Lets AI apps make a plan until payday, if the owner has said they may. Tuppence fills it in, as it does on the website. An app
# can't change a plan or delete one.
class StartPlanTool < MCP::Tool
  extend SafeToSpendAnswer

  NOT_ALLOWED = "The owner hasn't let you make plans. They can make one themselves on Tuppence's Plan page. If they'd like you to do it, they need to " \
    "disconnect you from Tuppence, connect you again, and leave the box about plans ticked when Tuppence asks."

  class CannotStart < StandardError; end

  tool_name "start_plan"
  title "Make a plan until payday"
  description <<~TEXT.squish
    Makes a plan until the owner's next payday, filled in with what they usually pay, and says what it leaves them to spend.
    Use it when safe_to_spend says there's no plan, or that the plan ends today, and the owner has said yes to making one.
    First tell them which accounts and which payday you'd use, starting from suggested_plan in safe_to_spend, and let them change those.
    It never changes or replaces a plan that's still going: if there is one, it does nothing.
    Afterwards, say that these are only guesses from what they usually pay, and ask them to check the plan on its page. That's where
    they can change or delete it, set money aside, and see what Tuppence thinks they may have forgotten.
  TEXT

  annotations read_only_hint: false, destructive_hint: false, idempotent_hint: false, open_world_hint: false

  input_schema(
    type: "object",
    properties: {
      accounts: {type: "array", minItems: 1, maxItems: 100, items: {type: "string"}, description: "The names of the owner's accounts to plan with, from safe_to_spend"},
      until: {type: "string", format: "date", description: "Their next payday, such as 2027-01-29"}
    },
    required: %w[accounts until],
    additionalProperties: false
  )

  output_schema(**SafeToSpendAnswer::SCHEMA)

  class << self
    # `until` is a word in Ruby, so it can't be read like the others.
    def call(server_context:, accounts:, **rest)
      return problem(NOT_ALLOWED) unless server_context.auth_info.scope?(McpEndpoint::PLANS_SCOPE)

      app = connected_app(server_context)
      day = read_day(rest.fetch(:until))
      # Two at once would make two plans.
      app.user.with_lock { start(app, accounts, day) }
      safe_to_spend_answer(app.user, may_plan: true)
    rescue CannotStart, ToolAnswers::BadDate => error
      problem(error.message)
    end

    private

    def start(app, names, day)
      current = app.user.current_plan
      raise CannotStart, "There's already a plan until #{current.ends_on.iso8601}, so nothing was changed. The owner can change it on Tuppence's Plan page." if current && !current.last_day?

      plan = Plan.start(app.user, account_ids: find_accounts(app.user, names).map(&:id), ends_on: day, made_by: app.name)
      raise CannotStart, "Nothing was made. The payday #{plan.errors[:ends_on].to_sentence}." if plan.errors[:ends_on].any?
      raise CannotStart, "Nothing was made. #{plan.errors.full_messages.to_sentence}." unless plan.persisted?
    end

    # Compares what apps are shown.
    def find_accounts(user, names)
      accounts = user.accounts.money.active.to_a
      names.map do |name|
        fitting = accounts.select { |account| HiddenNumbers.hide(account.name).casecmp?(name.squish) }
        raise CannotStart, "Nothing was made, because there's no open account called “#{name}”." if fitting.empty?
        raise CannotStart, "Nothing was made, because more than one account looks like “#{name}”. The owner can make the plan on Tuppence's Plan page." if fitting.many?

        fitting.first
      end
    end
  end
end
