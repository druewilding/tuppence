# Lets AI apps add, change and take out what's in the plan the owner is using, if the owner has said they may. PlanChange keeps what they
# did, so that the owner can undo it.
class ChangePlanTool < MCP::Tool
  extend PlanTools

  MINOR_UNITS = {type: "integer", minimum: -10**15, maximum: 10**15}.freeze
  ARRIVING = {type: "integer", minimum: 1, maximum: 10**15}.freeze
  # An amount to use a bit at a time, which is never paid a number of times.
  ONE_AMOUNT = %w[category bucket savings unexpected buffer].freeze
  # These only make sense as money that leaves or is kept.
  NEVER_COMING_IN = %w[category bucket unexpected buffer transfer].freeze

  tool_name "change_plan"
  title "Change the plan"
  description <<~TEXT.squish
    Adds things to the owner's plan until payday, changes their amounts or takes them out, and answers with the plan as it is now.
    Use it when the owner thinks of something the plan needs, such as "I have to pay the dentist 800 kr before payday", or wants more or less for something.
    Look at show_plan first. If something like it is there already, change that instead of adding another.
    Do what they asked for straight away. If they leave something for you to choose, such as where to find the money, say what you'd change and wait for them to say yes.
    Send everything that belongs together at once: if one part has a problem, nothing is changed.
    For something they've just paid that their bank hasn't said yet, use add_expected_payments instead.
    Afterwards, say what that leaves in the account, and if it's less than zero, that the plan no longer fits. The owner can undo it on the plan's page.
    It can't change the payday, add an account or delete the plan: the owner does that on the plan's page.
  TEXT

  annotations read_only_hint: false, destructive_hint: true, idempotent_hint: false, open_world_hint: false

  input_schema(
    type: "object",
    properties: {
      add: {
        type: "array", minItems: 1, maxItems: PlanChange::MOST,
        items: {
          type: "object",
          properties: {
            name: {type: "string", minLength: 1, maxLength: 200, description: "What it is. If it's to a shop or company, use the name its bank would write, as Tuppence ticks it off by that. Leave it out if there's an everyday_category"},
            everyday_category: {type: "string", description: "Instead of a name, for an amount to spend a bit at a time in one of the owner's spending categories, from list_categories"},
            minor_units: MINOR_UNITS.merge(description: "How much each time, in the currency's smallest unit, such as øre or pence. Less than zero for money that's coming in"),
            currency: {type: "string", enum: Money::DECIMAL_PLACES.keys},
            account: {type: "string", description: "The name of the account in the plan that it leaves. Only needed if several have this currency"},
            to_account: {type: "string", description: "The name of the account it goes to, if that's in the plan too"},
            arriving_minor_units: ARRIVING.merge(description: "What reaches to_account each time, in its own currency. Needed if that's a different one. Ask the owner, and never convert it yourself"),
            times: {type: "integer", minimum: 1, maximum: 31, description: "How many times it's paid until payday. Leave it out for once"},
            due_on: {type: "string", format: "date", description: "When it's due, if they said. It can't be after payday"}
          },
          required: %w[minor_units currency],
          additionalProperties: false
        }
      },
      change: {
        type: "array", minItems: 1, maxItems: PlanChange::MOST,
        items: {
          type: "object",
          properties: {
            id: {type: "integer", description: "From show_plan"},
            minor_units: MINOR_UNITS.merge(description: "The new amount each time, in the same currency. It's the whole amount, with anything that's been used already"),
            times: {type: "integer", minimum: 1, maximum: 31, description: "The new number of times, counting any that have been paid"},
            arriving_minor_units: ARRIVING.merge(description: "What reaches to_account each time. Needed with minor_units if that has another currency. Ask the owner, and never convert it yourself")
          },
          required: %w[id],
          additionalProperties: false
        }
      },
      remove: {type: "array", minItems: 1, maxItems: PlanChange::MOST, items: {type: "integer"}, description: "The ids of things to take out, from show_plan"}
    },
    additionalProperties: false
  )

  output_schema(**PlanTools::SCHEMA)

  class << self
    def call(server_context:, add: [], change: [], remove: [])
      explaining_problems do
        app = planning_app(server_context)
        buckets = may_see_buckets?(server_context)
        # One change at a time, so that what's kept for undoing it is right.
        plan = app.user.with_lock { current_plan(app.user).tap { |current| make(current, app, add, change, remove, buckets:) } }
        plan_answer(Plan.find(plan.id), buckets:)
      end
    end

    private

    def make(plan, app, add, change, remove, buckets:)
      ids = [*change.pluck(:id), *remove]
      refuse("say what to add, change or remove") if add.empty? && ids.empty?
      refuse("each id can only be there once") if ids.uniq != ids
      missing = ids - plan.lines.map(&:id)
      refuse("there's nothing in the plan with the id #{missing.to_sentence}. Use show_plan to see what's there") if missing.any?
      refuse("what goes in the owner's buckets is only for apps that they let look after those, and they haven't let you") if !buckets && plan.lines.any? { |line| line.kind == "bucket" && ids.include?(line.id) }

      changed = change.map { |details| changed_line(plan.lines.find { |line| line.id == details[:id] }, details) }
      added = add.each_with_object([]) { |details, lines| lines << new_line(plan, details, taken: [*plan.lines.reject { |line| remove.include?(line.id) }, *lines]) }
      return if PlanChange.make(plan, app:, added:, changed:, removed: plan.lines.select { |line| remove.include?(line.id) })

      refuse([*added, *changed].select { |line| line.errors.any? }.map { |line| "#{shown(line)}: #{line.errors.full_messages.to_sentence.downcase_first}" }.join(". "))
    end

    def changed_line(line, details)
      amounts = details.slice(:minor_units, :times, :arriving_minor_units)
      refuse("say what to change about #{shown(line)}") if amounts.empty?
      refuse("#{shown(line)} is one amount, so change that instead of how many times") if details[:times] && ONE_AMOUNT.include?(line.kind)
      refuse("#{shown(line)} doesn't change currency, so leave out arriving_minor_units") if details[:arriving_minor_units] && !line.exchange?
      refuse("#{shown(line)} changes currency, so ask the owner how much would arrive too") if details[:minor_units] && line.exchange? && !details[:arriving_minor_units]
      refuse("#{shown(line)} can't be less than zero") if details[:minor_units]&.negative? && (line.to_account || NEVER_COMING_IN.include?(line.kind))

      line.assign_attributes(repeats: line.repeats || line.times > 1 || details[:times].to_i > 1, **amounts)
      line
    end

    # `taken` is what the plan will have already.
    def new_line(plan, details, taken:)
      refuse("everything to add needs either a name or an everyday_category") unless details.key?(:name) ^ details.key?(:everyday_category)
      what = details[:name] || details[:everyday_category]
      account = find_account(plan, details, what)
      refuse("#{what} needs an amount") if details[:minor_units].zero?
      times = details[:times] || 1
      line = PlanLine.new(plan:, account:, minor_units: details[:minor_units], times:, repeats: times > 1, due_on: due_on(plan, details, what))
      details[:name] ? name_line(line, details, plan) : budget_line(line, details, plan, taken)
      line
    end

    def name_line(line, details, plan)
      line.assign_attributes(kind: "other", name: details[:name])
      line.to_account = in_plan(plan, details[:to_account]) if details[:to_account]
      refuse("#{details[:name]} can't be less than zero, as it goes to another account") if line.to_account && line.minor_units.negative?
      refuse("#{details[:name]} changes currency, so ask the owner how much would arrive") if line.exchange? && !details[:arriving_minor_units]
      refuse("#{details[:name]} doesn't change currency, so leave out arriving_minor_units") if details[:arriving_minor_units] && !line.exchange?
      line.arriving_minor_units = details[:arriving_minor_units]
    end

    def budget_line(line, details, plan, taken)
      name = details[:everyday_category]
      # Compares what apps are shown.
      category = plan.user.accounts.categories.where(kind: "spending").find { |some| HiddenNumbers.hide(some.name).casecmp?(name.squish) }
      refuse("there's no spending category called “#{name}”. See list_categories") unless category
      refuse("#{name} is one amount until payday, so only send minor_units, currency and account with it") if details.keys.intersect?(%i[to_account arriving_minor_units times due_on])
      refuse("#{name} can't be less than zero") if line.minor_units.negative?
      refuse("the plan already has #{name} for that account. Change that instead") if taken.any? { |some| some.kind == "category" && some.account_id == line.account_id && some.category_id == category.id }
      line.assign_attributes(kind: "category", category:, name: category.name)
    end

    def find_account(plan, details, what)
      currency = details[:currency]
      if details[:account]
        account = in_plan(plan, details[:account])
        return account if account.currency == currency

        refuse("#{shown(account)} is in #{account.currency}, not #{currency}. Ask the owner how much it is in #{account.currency}")
      end

      fitting = plan.ordered_accounts.select { |account| account.currency == currency }
      refuse("no account in the plan is in #{currency}. Ask the owner which one #{what} comes from, and how much it is in its currency") if fitting.empty?
      refuse("it isn't clear which account #{what} comes from. Ask the owner: it could be #{fitting.map { |account| shown(account) }.to_sentence(two_words_connector: " or ", last_word_connector: " or ")}") if fitting.many?
      fitting.first
    end

    def in_plan(plan, name)
      account = find_accounts(plan.user, [name]).first
      plan.ordered_accounts.include?(account) ? account : refuse("#{shown(account)} isn't in the plan. The owner can add it on the plan's page")
    end

    def due_on(plan, details, what)
      day = read_day(details[:due_on])
      refuse("#{what} is due after payday, on #{plan.ends_on.iso8601}, so it's for the next plan. The owner could put money aside for it now") if day && day > plan.ends_on
      refuse("#{what} is due before the plan started, on #{plan.starts_on.iso8601}") if day && day < plan.starts_on
      day
    end

    def shown(thing) = HiddenNumbers.hide(thing.name)

    def refuse(words) = raise(PlanTools::BadChange, "Nothing was changed: #{words}.")
  end
end
