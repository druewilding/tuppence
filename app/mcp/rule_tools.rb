# What the tools for the owner's rules have in common. The rules themselves are in CategoryRule, and RuleChange adds and
# removes them.
module RuleTools
  include ToolAnswers

  NOT_ALLOWED = "The owner hasn't let you look after their rules. If they'd like you to, they need to disconnect you from Tuppence, connect you again, " \
    "and tick the box about rules when Tuppence asks. Until then, suggest rules for them to add on Tuppence's Rules page."

  AMOUNTS = {
    at_least_minor_units: {type: "integer", minimum: 1, maximum: 10**15, description: "Only fits payments of at least this much, in the currency's smallest unit, such as øre or pence"},
    at_most_minor_units: {type: "integer", minimum: 1, maximum: 10**15, description: "Only fits payments of at most this much"},
    currency: {type: "string", description: "The ISO 4217 code of the currency those amounts are in. Needed if there are any"}
  }.freeze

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
            words: {type: "string", maxLength: 100, description: "What the payment's name has in it, such as part of a shop's name"},
            category: {type: "string", description: "The name of one of the owner's categories, from list_categories. Only the owner can add rules for accounts that Tuppence can't see"},
            kind: {type: "string", enum: Account::CATEGORY_KINDS, description: "Only needed if there's a spending category and an income one with that name"},
            **AMOUNTS
          },
          required: %w[words category],
          additionalProperties: false
        }
      }
    },
    required: %w[rules],
    additionalProperties: false
  }.freeze

  # How an answer describes a rule.
  RULE = {
    words: {type: "string", description: "Hidden if the rule is for an account that Tuppence can't see, unless the owner lets you see every name"},
    category: {type: "string"},
    kind: ToolAnswers::SORTED_KIND,
    at_least: {anyOf: [ToolAnswers::AMOUNT, {type: "null"}]},
    at_most: {anyOf: [ToolAnswers::AMOUNT, {type: "null"}]},
    payments: {type: "integer", description: "How many payments it sorts, leaving out any whose name is hidden from you"}
  }.freeze

  HIDDEN_WORDS = "[words hidden]"

  HIDDEN_NOTE = "Payments whose names are hidden from you aren't counted, so rules may sort more than this. The owner can see them on Tuppence's Rules page, " \
    "or let you see every name on its Connected apps page."
  NOTE = {type: ["string", "null"]}.freeze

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
  rescue NotAllowed, BadRules => error
    problem(error.message)
  end

  # Turns what an app sent into rules that aren't saved yet.
  def draft(rules, user)
    categories = user.accounts.categories.to_a
    problems = []
    drafts = rules.map do |rule|
      # Compares what apps are shown.
      fitting = categories.select { |category| HiddenNumbers.hide(category.name).casecmp?(rule[:category].squish) && [nil, category.kind].include?(rule[:kind]) }
      problems << "“#{rule[:words]}”: there's no category called “#{rule[:category]}”" if fitting.empty?
      problems << "“#{rule[:words]}”: “#{rule[:category]}” is both a spending and an income category, so say which kind" if fitting.many?
      CategoryRule.new(user:, category: fitting.first, **rule.except(:category, :kind))
    end
    refuse(problems) if problems.any?
    drafts
  end

  def refuse_invalid(drafts)
    refuse(drafts.select { |rule| rule.errors.any? }.map { |rule| "“#{rule.words}”: #{rule.errors.full_messages.to_sentence.downcase_first}" })
  end

  def refuse(problems) = raise(BadRules, "Nothing was changed, because some rules have a problem. #{problems.join(". ")}.")

  # The words of a rule for an account that Tuppence can't see often have the same person's name in them as the account.
  def shown_words(rule, app) = (rule.category.unseen? && !app.sees_names?) ? HIDDEN_WORDS : HiddenNumbers.hide(rule.words)

  def describe_rule(rule, payments, app)
    {
      words: shown_words(rule, app),
      category: sorted_name(rule.category, app),
      kind: rule.category.kind,
      at_least: (amount(rule.at_least) if rule.at_least),
      at_most: (amount(rule.at_most) if rule.at_most),
      payments:
    }
  end
end
