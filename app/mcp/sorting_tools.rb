# What the tools for putting single payments in categories have in common. SortingChange does it.
module SortingTools
  include ToolAnswers

  NOT_ALLOWED = "The owner hasn't let you sort single payments. If they'd like you to, they need to disconnect you from Tuppence, connect you again, " \
    "and leave the box about single payments ticked when Tuppence asks. Until then, give them the link to each payment, from find_payments, so that they can do it."

  BUSY = "Nothing was changed, because Tuppence was busy with something else. Try again in a moment."

  # What an app would like to do.
  CHOICES = {
    type: "object",
    properties: {
      payments: {
        type: "array",
        minItems: 1,
        maxItems: SortingChange::MOST,
        items: {
          type: "object",
          properties: {
            payment_id: {type: "integer", description: "From find_payments"},
            category: {type: "string", description: "The name of one of the owner's categories, from list_categories. Money in can go in a spending category, which makes it a refund. Leave it out if there's an unseen_account_id"},
            kind: {type: "string", enum: Account::CATEGORY_KINDS, description: "Only needed for money in, if there's a spending category and an income one with that name"},
            unseen_account_id: ToolAnswers::UNSEEN_ID
          },
          required: %w[payment_id],
          additionalProperties: false
        }
      }
    },
    required: %w[payments],
    additionalProperties: false
  }.freeze

  ANSWER = {
    type: "object",
    properties: {
      payments: {
        type: "array",
        items: {
          type: "object",
          properties: {
            **ToolAnswers::PAYMENT,
            category_before: {type: "string"},
            sorted_before_by: {type: "string", enum: %w[nobody rule owner], description: "Who chose that category. 'owner' includes another app that sorted it for them, and if they said it has none"},
            category_after: {type: "string"},
            kind_after: ToolAnswers::SORTED_KIND,
            refund: {type: "boolean", description: "Whether it then counts as a refund, which comes off what was spent in that category"},
            changes: {type: "boolean", description: "False if it's in that category already, so there's nothing to do"}
          },
          required: [*ToolAnswers::PAYMENT.keys.map(&:to_s), "category_before", "sorted_before_by", "category_after", "kind_after", "refund", "changes"],
          additionalProperties: false
        }
      },
      changes_in_all: {type: "integer"}
    },
    required: %w[payments changes_in_all],
    additionalProperties: false
  }.freeze

  class NotAllowed < StandardError; end
  class BadChoice < StandardError; end

  private

  def sorting_app(server_context)
    raise NotAllowed, NOT_ALLOWED unless server_context.auth_info.scope?(McpEndpoint::SORTING_SCOPE)

    connected_app(server_context)
  end

  def explaining_problems
    yield
  rescue NotAllowed, BadChoice, ToolAnswers::NoSuchAccount => error
    problem(error.message)
  rescue SortingChange::Problem => error
    problem("Nothing was changed. #{error.message}")
  rescue ActiveRecord::StatementTimeout
    problem(BUSY)
  end

  # What an app sent, as payments under the names it may see, each with its new category.
  def read_choices(wanted, app, server_context)
    refuse("Each payment can only be there once") if wanted.uniq { |choice| choice[:payment_id] }.size < wanted.size

    payments = PayeeSummary.new(app.user, show_names: app.sees_names?).payments.index_by(&:movement_id)
    categories = app.user.accounts.categories.to_a
    wanted.map do |choice|
      payment = payments[choice[:payment_id]] || refuse("There's no payment with the id #{choice[:payment_id]} that can be sorted. It may be a transfer now")
      [payment, new_category(choice, payment, categories, app, server_context)]
    end
  end

  def new_category(choice, payment, categories, app, server_context)
    refuse("Payment #{payment.movement_id} needs either a category or an unseen_account_id") unless choice.key?(:category) ^ choice.key?(:unseen_account_id)
    return unseen_account(choice[:unseen_account_id], app.user, server_context) if choice[:unseen_account_id]

    # Compares what apps are shown.
    called = categories.select { |category| HiddenNumbers.hide(category.name).casecmp?(choice[:category].squish) && [nil, category.kind].include?(choice[:kind]) }
    refuse("There's no category called “#{choice[:category]}”") if called.empty?
    fitting = called.select { |category| payment.direction == "in" || category.kind == "spending" }
    refuse("Payment #{payment.movement_id} is money out, and “#{choice[:category]}” is only for money in") if fitting.empty?
    refuse("“#{choice[:category]}” is both a spending and an income category, so say which kind payment #{payment.movement_id} is") if fitting.many?
    fitting.sole
  end

  def refuse(problem) = raise(BadChoice, "Nothing was changed. #{problem}.")

  def sorted_by(payments)
    Movement.where(id: payments.map(&:movement_id)).pluck(:id, :category_rule_id, :kept_from_rules).to_h { |id, rule, kept| [id, rule ? "rule" : ("owner" if kept)] }
  end

  # Made before anything is changed.
  def describe_choices(choices, app)
    sorted_by = sorted_by(choices.map(&:first))
    payments = choices.map do |payment, category|
      before = payment.category
      # A refund that the owner gave no category is one they've sorted.
      nobody = before.uncategorised? && before.kind == ((payment.direction == "in") ? "income" : "spending")
      {
        **describe_payment(payment),
        category_before: sorted_name(before, app),
        sorted_before_by: sorted_by[payment.movement_id] || (nobody ? "nobody" : "owner"),
        category_after: sorted_name(category, app),
        kind_after: category.kind,
        refund: payment.direction == "in" && category.kind == "spending",
        changes: before != category
      }
    end
    {payments:, changes_in_all: payments.count { |payment| payment[:changes] }}
  end
end
