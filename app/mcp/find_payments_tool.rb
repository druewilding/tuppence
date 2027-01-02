# Lets AI apps find single payments, each with a link to its page, where the owner can change it. PaymentSearch does the
# finding, and PayeeSummary the hiding.
class FindPaymentsTool < MCP::Tool
  extend ToolAnswers

  MOST = 200

  HIDDEN_NOTE = "Some payments have a hidden name, because it could be a person's, and those can't be found by words. The owner can let you see every name, " \
    "on Tuppence's AI apps page. Until then, describe hidden ones by their amounts and dates, and don't guess who they are."

  class BadSearch < StandardError; end

  tool_name "find_payments"
  title "Find payments"
  description <<~TEXT.squish
    Finds the owner's single payments, with the newest first, by words from the name, amount, date, category or account. Everything you ask for has to fit.
    Use it when they ask about one payment, or what's in a category, or to look for payments that may be in the wrong one. To see what they spend at each shop, use summarise_payments.
    To put some in another category, try it with preview_sorting and then use sort_payments, if the owner lets you. Each one also has a page where the owner can change it, so when you suggest changing one, give them its link, along with its name, date and amount.
    If several payments at one shop are in the wrong category, a rule may be quicker, but it won't move any that the owner sorted themselves.
    If a rule put it there, rule_id says which, and list_rules what it says.
    Refunds are money in, with a spending category. Transfers between the owner's own accounts aren't here once they've said that's what they are.
    Names are as the bank wrote them, and own_name is what the owner calls it, if they've let you see that. own_note is their note about it. Words can be from any of them, so you can find a meal by what they wrote about it. To give one a name, use name_payments, and to write a note, write_notes. Account numbers are never included, and some names are hidden.
  TEXT

  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema(
    type: "object",
    properties: {
      words: {type: "string", minLength: 1, maxLength: 100, description: "Words, or parts of them, that are all in the payment's name or note, such as part of a shop's name. Don't put amounts here"},
      **ToolAnswers::DAYS,
      category: {type: "string", description: "The name of a category, from list_categories"},
      uncategorised_only: {type: "boolean", description: "Only payments without a category. Leaves out one side of a transfer between the owner's accounts, as Tuppence is waiting for the other. False if left out"},
      account: {type: "string", description: "The name of one of the owner's accounts, or part of it"},
      direction: {type: "string", enum: %w[in out], description: "Only money that came in, or only money that went out"},
      at_least_minor_units: {type: "integer", minimum: 0, maximum: 10**15, description: "Only payments of at least this much, in the currency's smallest unit, such as øre or pence"},
      at_most_minor_units: {type: "integer", minimum: 0, maximum: 10**15, description: "Only payments of at most this much. For an exact amount, give both"},
      currency: {type: "string", enum: Money::DECIMAL_PLACES.keys, description: "Only payments in this currency (ISO 4217). Needed if there are any amounts"},
      limit: {type: "integer", minimum: 1, maximum: MOST, description: "How many payments to list. 50 if left out"},
      offset: {type: "integer", minimum: 0, description: "How many payments to skip, to carry on from an earlier answer"}
    },
    additionalProperties: false
  )

  output_schema(
    type: "object",
    properties: {
      payments: {
        type: "array",
        items: {
          type: "object",
          properties: {
            **ToolAnswers::PAYMENT,
            own_name: ToolAnswers::OWN_NAME,
            own_note: ToolAnswers::OWN_NOTE,
            category: {type: "string"},
            kind: ToolAnswers::SORTED_KIND,
            uncategorised: {type: "boolean"},
            rule_id: {type: ["integer", "null"], description: "The rule that chose the category. Null if none did, or if it goes by something that's hidden from you"},
            shop_type: {type: ["string", "null"], enum: [*ShopType::KEYS, nil], description: "What type of shop it was, if the bank says"},
            page: {type: "string", description: "Where the owner can see this payment and change it, once they've signed in"}
          },
          required: %w[payment_id name direction amount date account own_name own_note category kind uncategorised rule_id shop_type page],
          additionalProperties: false
        }
      },
      payments_in_all: {type: "integer"},
      next_offset: {type: ["integer", "null"], description: "The offset for the next part, or null if this is the end"},
      note: {type: ["string", "null"]}
    },
    required: %w[payments payments_in_all next_offset note],
    additionalProperties: false
  )

  class << self
    def call(server_context:, from: nil, to: nil, category: nil, account: nil, at_least_minor_units: nil, at_most_minor_units: nil, currency: nil, limit: 50, offset: 0, **wanted)
      raise BadSearch, "Say which currency those amounts are in." if (at_least_minor_units || at_most_minor_units) && !currency

      app = connected_app(server_context)
      all = PaymentSearch.new(app.user, show_names: app.sees_names?, show_own_names: app.sees_own_names?, show_notes: app.writes_notes?, days: days(from, to), amounts: at_least_minor_units..at_most_minor_units, currency:,
        categories: (categories_called(category, app) if category), accounts: (accounts_called(account, app) if account), **wanted).payments

      shown = all.drop(offset).first(limit)
      rules = app.user.category_rules.where(id: shown.filter_map(&:rule_id)).index_by(&:id)
      answer_with(
        payments: shown.map { |payment| describe(payment, rules[payment.rule_id], app) },
        payments_in_all: all.size,
        next_offset: (offset + limit if offset + limit < all.size),
        # It mustn't depend on whether the words fit a hidden name.
        note: (HIDDEN_NOTE if !app.sees_names? && (wanted[:words] || all.any? { |payment| payment.name.nil? }))
      )
    rescue BadSearch, ToolAnswers::BadDate => error
      problem(error.message)
    end

    private

    # There can be a spending category and an income one with the same name.
    def categories_called(name, app)
      found = called(name, [*app.user.accounts.any_category, *app.user.accounts.unseen]) { |category| sorted_name(category, app) }
      found.presence || raise(BadSearch, "There's no category called “#{name}”. Use list_categories to see them.")
    end

    # Closed ones too, as their payments are still there.
    def accounts_called(name, app)
      found = called(name, app.user.accounts.money) { |account| HiddenNumbers.hide(account.name) }
      found.presence || raise(BadSearch, "There's no account called “#{name}”.")
    end

    def describe(payment, rule, app)
      shop_type = ShopType.for_code(payment.shop_kind)&.key
      {
        **describe_payment(payment),
        own_name: payment.own_name,
        own_note: payment.own_note,
        category: sorted_name(payment.category, app),
        kind: payment.category.kind,
        uncategorised: payment.category.uncategorised?,
        # Saying more than the name it's shown could help an app guess the rest, by adding rules.
        rule_id: (rule.id if rule && payment.name && rule.fits_name?(payment.name.unicode_normalize, shop_type)),
        shop_type:,
        page: "#{Rails.configuration.x.root_url}/money/#{payment.movement_id}/edit"
      }
    end
  end
end
