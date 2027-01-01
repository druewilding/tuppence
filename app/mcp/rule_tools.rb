# What the tools for the owner's rules have in common. The rules themselves are in CategoryRule, and RuleChange adds and
# removes them.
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
    problems = []
    drafts = rules.map do |rule|
      unless rule.key?(:category) ^ rule.key?(:unseen_account_id)
        refuse(["#{CategoryRule.new(words: rule[:words], shop_type: rule[:shop_type]).title}: it needs either a category or an unseen_account_id"])
      end
      if (id = rule[:unseen_account_id])
        next CategoryRule.new(user:, category: unseen_account(id, user, server_context), **rule.except(:unseen_account_id, :kind, :money_in_too))
      end

      # Compares what apps are shown.
      fitting = categories.select { |category| HiddenNumbers.hide(category.name).casecmp?(rule[:category].squish) && [nil, category.kind].include?(rule[:kind]) }
      drafted = CategoryRule.new(user:, category: fitting.first, money_in_too: true, **rule.except(:category, :kind))
      problems << "#{drafted.title}: there's no category called “#{rule[:category]}”" if fitting.empty?
      problems << "#{drafted.title}: “#{rule[:category]}” is both a spending and an income category, so say which kind" if fitting.many?
      drafted
    end
    refuse(problems) if problems.any?
    drafts
  end

  def refuse_invalid(drafts)
    refuse(drafts.select { |rule| rule.errors.any? }.map { |rule| "#{rule.title}: #{rule.errors.full_messages.to_sentence.downcase_first}" })
  end

  def refuse(problems) = raise(BadRules, "Nothing was changed, because some rules have a problem. #{problems.join(". ")}.")

  # The words of a rule for an account that Tuppence can't see often have the same person's name in them as the account.
  # Nil for a rule that's for a type of shop.
  def shown_words(rule, app)
    return if rule.for_shop_type?

    (rule.category.unseen? && !app.sees_names?) ? HIDDEN_WORDS : HiddenNumbers.hide(rule.words)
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
