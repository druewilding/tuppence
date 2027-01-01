# What the tools for the owner's rules have in common. The rules themselves are in CategoryRule, and RuleChange adds,
# changes and removes them.
module RuleTools
  include ToolAnswers

  NOT_ALLOWED = "The owner hasn't let you look after their rules. If they'd like you to, they need to disconnect you from Tuppence, connect you again, " \
    "and leave the box about rules ticked when Tuppence asks. Until then, suggest rules for them to add on Tuppence's Rules page."

  AMOUNTS = {
    at_least_minor_units: {type: "integer", minimum: 1, maximum: 10**15, description: "Only fits payments of at least this much, in the currency's smallest unit, such as øre or pence"},
    at_most_minor_units: {type: "integer", minimum: 1, maximum: 10**15, description: "Only fits payments of at most this much"},
    currency: {type: "string", description: "The ISO 4217 code of the currency those amounts are in. Needed if there are any"}
  }.freeze

  SHOP_TYPES = ShopType::ALL.map { |type| "#{type.key} (#{type.name})" }.to_sentence.freeze

  # Rules that an app would like to add.
  DRAFTS = {
    type: "object",
    properties: {
      rules: {
        type: "array",
        minItems: 1,
        maxItems: RuleChange::MOST,
        items: {
          type: "object",
          properties: {
            words: {type: "string", maxLength: 100, description: "What the payment's name has in it, such as part of a shop's name. Leave it out if there's a shop_type"},
            shop_type: {type: "string", enum: ShopType::KEYS, description: "Instead of words, for every card payment at one type of shop. Only for spending categories. The types are #{SHOP_TYPES}"},
            category: {type: "string", description: "The name of one of the owner's categories, from list_categories. Leave it out if there's an unseen_account_id"},
            unseen_account_id: ToolAnswers::UNSEEN_ID,
            kind: {type: "string", enum: Account::CATEGORY_KINDS, description: "Only needed if there's a spending category and an income one with that name"},
            money_in_too: {type: "boolean", description: "For a spending category: whether to sort money in as well, such as refunds, or friends paying the owner back. It comes off what was spent there. True if left out. Other categories ignore it"},
            whole_words: {type: "boolean", description: "Whether the words have to end where a word does. Use it for short names, so that “bar” fits Juice Bar but not Barber. False if left out"},
            **AMOUNTS
          },
          additionalProperties: false
        }
      }
    },
    required: %w[rules],
    additionalProperties: false
  }.freeze

  # Changes that an app would like to make to rules that are there already.
  CHANGES = {
    type: "array",
    minItems: 1,
    maxItems: RuleChange::MOST,
    description: "Rules to change. Anything left out stays as it is",
    items: {
      type: "object",
      properties: {
        id: {type: "integer", description: "From list_rules"},
        words: {type: "string", maxLength: 100, description: "New words, unless it's a rule for a type of shop"},
        category: {type: "string", description: "The name of another category, from list_categories"},
        unseen_account_id: ToolAnswers::UNSEEN_ID,
        kind: {type: "string", enum: Account::CATEGORY_KINDS, description: "Only needed with a category, if there's a spending one and an income one with that name"},
        money_in_too: {type: "boolean", description: "For a spending category: whether to sort money in as well, such as refunds"},
        whole_words: {type: "boolean", description: "Whether the words have to end where a word does"},
        at_least_minor_units: {type: %w[integer null], minimum: 1, maximum: 10**15, description: "Only fit payments of at least this much. Null takes the limit away"},
        at_most_minor_units: {type: %w[integer null], minimum: 1, maximum: 10**15, description: "Only fit payments of at most this much. Null takes the limit away"},
        currency: {type: "string", description: "The ISO 4217 code of the currency those amounts are in, if it has none yet"}
      },
      required: %w[id],
      additionalProperties: false
    }
  }.freeze

  # How an answer describes a rule.
  RULE = {
    words: {type: ["string", "null"], description: "Null if it's for a type of shop. Hidden if the rule is for an account that Tuppence can't see, unless the owner lets you see every name"},
    shop_type: {type: ["string", "null"], description: "The type of shop it's for, or null if it has words"},
    category: {type: "string"},
    kind: ToolAnswers::SORTED_KIND,
    money_in_too: {type: "boolean", description: "Whether it sorts money in as well, though its category is for money out"},
    whole_words: {type: "boolean"},
    at_least: {anyOf: [ToolAnswers::AMOUNT, {type: "null"}]},
    at_most: {anyOf: [ToolAnswers::AMOUNT, {type: "null"}]},
    payments: {type: "integer", description: "How many payments it sorts, leaving out any whose name is hidden from you"}
  }.freeze

  # How the tools that save rules describe what they did.
  SAVED = {
    type: "object",
    properties: {
      rules: {
        type: "array",
        items: {
          type: "object",
          properties: {id: {type: "integer"}, **RULE},
          required: ["id", *RULE.keys.map(&:to_s)],
          additionalProperties: false
        }
      },
      payments_in_all: {type: "integer"},
      note: {type: ["string", "null"]}
    },
    required: %w[rules payments_in_all note],
    additionalProperties: false
  }.freeze

  HIDDEN_WORDS = "[words hidden]"

  HIDDEN_NOTE = "Payments whose names are hidden from you aren't counted, so rules may sort more than this. The owner can see them on Tuppence's Rules page, " \
    "or let you see every name on its AI apps page."
  NOTE = {type: ["string", "null"]}.freeze

  BUSY = "Nothing was changed, because Tuppence was busy with something else. Try again in a moment, and send one request about rules at a time."

  class NotAllowed < StandardError; end
  class BadRules < StandardError; end

  private

  # The app that's asking, if the owner let it do this. /mcp itself only checks that an app may read.
  def rules_app(server_context)
    raise NotAllowed, NOT_ALLOWED unless server_context.auth_info.scope?(McpEndpoint::RULES_SCOPE)

    connected_app(server_context)
  end

  # The payments an app may know the names of. Only ever tell it which rules fit these, by the names it sees, or it could
  # find out a hidden name or number by guessing.
  def visible_payments(app) = PayeeSummary.new(app.user, show_names: app.sees_names?)

  def note(app) = (HIDDEN_NOTE unless app.sees_names?)

  def explaining_problems
    yield
  rescue NotAllowed, BadRules, ToolAnswers::NoSuchAccount => error
    problem(error.message)
  rescue ActiveRecord::StatementTimeout
    # Even a preview writes to the database before it takes everything back, and only one thing can do that at a time.
    problem(BUSY)
  end

  # Turns what an app sent into rules that aren't saved yet.
  def draft(rules, server_context)
    user = connected_app(server_context).user
    categories = user.accounts.categories.to_a
    draft_each(rules) do |rule, problems|
      unless rule.key?(:category) ^ rule.key?(:unseen_account_id)
        refuse(["#{CategoryRule.new(words: rule[:words], shop_type: rule[:shop_type]).title}: it needs either a category or an unseen_account_id"])
      end
      if (id = rule[:unseen_account_id])
        next CategoryRule.new(user:, category: unseen_account(id, user, server_context), **rule.except(:unseen_account_id, :kind, :money_in_too))
      end

      drafted = CategoryRule.new(user:, money_in_too: true, **rule.except(:category, :kind))
      drafted.category = named_category(rule, drafted.title, categories, problems)
      drafted
    end
  end

  # The owner's rules with what an app would like to change about them, which isn't saved yet.
  def draft_changes(changes, server_context)
    app = connected_app(server_context)
    categories = app.user.accounts.categories.to_a
    ids = changes.pluck(:id)
    rules = app.user.category_rules.where(id: ids).includes(:category).index_by(&:id)
    missing = ids - rules.keys
    refuse(["There's no rule with the id #{missing.to_sentence}. Use list_rules to see them"]) if missing.any?
    refuse(["Each rule can only be changed once"]) if ids.uniq.size < ids.size

    draft_each(changes) do |change, problems|
      rule = rules.fetch(change[:id])
      # In an ordinary category, its words wouldn't be hidden any more.
      next problems << "Rule #{rule.id}: its words are hidden from you, so only the owner can change it" if words_hidden?(rule, app)
      next problems << "Rule #{rule.id}: give it a category or an unseen_account_id, not both" if change.key?(:category) && change.key?(:unseen_account_id)

      rule.assign_attributes(change.except(:id, :category, :kind, :unseen_account_id))
      rule.category = unseen_account(change[:unseen_account_id], app.user, server_context) if change[:unseen_account_id]
      if change[:category]
        rule.category = named_category(change, "Rule #{rule.id}", categories, problems) || next
      end
      problems << "Rule #{rule.id}: it's like that already" unless rule.changed?
      rule
    end
  end

  # Goes through them all, to find every problem at once.
  def draft_each(wanted)
    problems = []
    drafts = wanted.map { |one| yield one, problems }
    refuse(problems) if problems.any?
    drafts
  end

  # Compares what apps are shown.
  def named_category(wanted, title, categories, problems)
    fitting = categories.select { |category| HiddenNumbers.hide(category.name).casecmp?(wanted[:category].squish) && [nil, category.kind].include?(wanted[:kind]) }
    problems << "#{title}: there's no category called “#{wanted[:category]}”" if fitting.empty?
    problems << "#{title}: “#{wanted[:category]}” is both a spending and an income category, so say which kind" if fitting.many?
    fitting.first
  end

  def refuse_invalid(drafts, app)
    refuse(drafts.select { |rule| rule.errors.any? }.map { |rule| "#{rule.title}: #{rule.twin ? about_twin(rule.twin, app) : rule.errors.full_messages.to_sentence.downcase_first}" })
  end

  # Says which rule is in the way, so that an app can suggest changing that one.
  def about_twin(twin, app)
    # If it isn't saved, it was one of the others that the app sent.
    there = app.user.category_rules.includes(:category).find_by(id: twin.id)
    return "two of the rules you sent would be the same" unless there
    # The same whether or not its words are hidden, or this would say that an app had guessed them.
    return "it already has a rule. Look for it with list_rules, and change it with change_rules. If it isn't there, only the owner can change it" unless app.sees_names?

    only = {"spending" => ", but only money out", "income" => ", but only money in"}[there.only_kind]
    "it already has a rule, with the id #{there.id}, which puts it in #{sorted_name(there.category, app)}#{only}. You can change that one with change_rules"
  end

  def refuse(problems) = raise(BadRules, "Nothing was changed, because some rules have a problem. #{problems.join(". ")}.")

  # The words of a rule for an account that Tuppence can't see often have the same person's name in them as the account.
  # Nil for a rule that's for a type of shop.
  def shown_words(rule, app)
    return if rule.for_shop_type?

    words_hidden?(rule, app) ? HIDDEN_WORDS : HiddenNumbers.hide(rule.words)
  end

  def words_hidden?(rule, app) = rule.category.unseen? && !app.sees_names?

  # What the tools that save rules answer with.
  def describe_saved(rules, app)
    found = CategorySorter.new(app.user, names: visible_payments(app).names).tally
    described = rules.map { |rule| {id: rule.id, **describe_rule(rule, found[rule.id].size, app)} }
    {rules: described, payments_in_all: described.sum { |rule| rule[:payments] }, note: note(app)}
  end

  def describe_rule(rule, payments, app)
    {
      words: shown_words(rule, app),
      shop_type: rule.shop_type,
      category: sorted_name(rule.category, app),
      kind: rule.category.kind,
      money_in_too: rule.both_ways?,
      whole_words: rule.whole_words?,
      at_least: (amount(rule.at_least) if rule.at_least),
      at_most: (amount(rule.at_most) if rule.at_most),
      payments:
    }
  end
end
