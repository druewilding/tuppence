# Lets AI apps see payments a shop at a time, to help the owner sort them. The gathering and hiding is in PayeeSummary.
class SummarisePaymentsTool < MCP::Tool
  extend ToolAnswers

  MOST = 200
  # What's always there, even if the answer is brief.
  BRIEF = %i[name direction payments typical last_on shop_type].freeze

  HIDDEN_NOTE = "Names are hidden unless they look like a business. The owner can let you see them all, on Tuppence's AI apps page. " \
    "Until then, describe hidden ones by their amounts and dates, and don't guess who they are."

  tool_name "summarise_payments"
  title "Payments by shop"
  description <<~TEXT.squish
    Gathers the owner's payments by who they were to or from, such as every payment at one supermarket, with the most frequent first.
    Use it to help them sort payments into categories, or when they ask what they spend at a shop or on regular bills.
    To help with sorting, set uncategorised_only, and brief if there are a lot, and suggest categories for several shops at a time. Ask about any you can't tell.
    For several payments at one shop, suggest a rule: some words from the name, and a category. For lots of small shops with the same shop_type, suggest one rule for that type. Try rules out with preview_rules.
    For one-offs, get their ids from find_payments and try preview_sorting.
    Money sent between the owner's own accounts is left out once they've said it's a transfer. Until then it's here as money out of one account
    and into the other: list_transfers finds both ends.
    Money to or from an account that Tuppence can't see, such as at another bank or someone else's, can be marked as a transfer too, once the owner has added that account on Tuppence's Transfers page.
    Account numbers are never included, and some names are hidden.
  TEXT

  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema(
    type: "object",
    properties: {
      **ToolAnswers::DAYS,
      uncategorised_only: {type: "boolean", description: "Only include payments without a category. Leaves out one side of a transfer between the owner's accounts, as Tuppence is waiting for the other. False if left out"},
      brief: {type: "boolean", description: "Only the name, direction, number of payments, typical amount, last day and type of shop, for going through a long list. False if left out"},
      limit: {type: "integer", minimum: 1, maximum: MOST, description: "How many shops to list. 50 if left out"},
      offset: {type: "integer", minimum: 0, description: "How many shops to skip, to carry on from an earlier answer"}
    },
    additionalProperties: false
  )

  output_schema(
    type: "object",
    properties: {
      payees: {
        type: "array",
        items: {
          type: "object",
          properties: {
            name: {type: ["string", "null"], description: "Null if it's hidden"},
            direction: {type: "string", enum: %w[in out], description: "Whether the money came in or went out"},
            payments: {type: "integer"},
            total: ToolAnswers::AMOUNT,
            smallest: ToolAnswers::AMOUNT,
            typical: ToolAnswers::AMOUNT,
            largest: ToolAnswers::AMOUNT,
            first_on: {type: "string", format: "date"},
            last_on: {type: "string", format: "date"},
            merchant_category_code: {type: ["string", "null"], description: "What kind of shop it is (ISO 18245), if the bank says"},
            shop_type: {type: ["string", "null"], enum: [*ShopType::KEYS, nil], description: "The type of shop that a rule could be for"},
            accounts: {type: "array", items: {type: "string"}, description: "The owner's accounts it was paid from or into"},
            categories: {
              type: "array",
              items: {
                type: "object",
                properties: {
                  name: {type: "string"},
                  kind: ToolAnswers::SORTED_KIND,
                  uncategorised: {type: "boolean"},
                  payments: {type: "integer"}
                },
                required: %w[name kind uncategorised payments],
                additionalProperties: false
              }
            }
          },
          required: BRIEF.map(&:to_s),
          additionalProperties: false
        }
      },
      payees_in_all: {type: "integer"},
      payments_in_all: {type: "integer"},
      next_offset: {type: ["integer", "null"], description: "The offset for the next part, or null if this is the end"},
      hidden_names: {type: "integer", description: "How many of all the payees have a hidden name"},
      note: {type: ["string", "null"]}
    },
    required: %w[payees payees_in_all payments_in_all next_offset hidden_names note],
    additionalProperties: false
  )

  class << self
    def call(server_context:, from: nil, to: nil, uncategorised_only: false, brief: false, limit: 50, offset: 0)
      app = connected_app(server_context)
      all = PayeeSummary.new(app.user, days: days(from, to), uncategorised_only:, show_names: app.sees_names?).payees
      hidden = all.count { |payee| payee.name.nil? }

      answer_with(
        payees: all.drop(offset).first(limit).map { |payee| describe(payee, app).then { |described| brief ? described.slice(*BRIEF) : described } },
        payees_in_all: all.size,
        payments_in_all: all.sum(&:count),
        next_offset: (offset + limit if offset + limit < all.size),
        hidden_names: hidden,
        note: (HIDDEN_NOTE if hidden.positive?)
      )
    rescue ToolAnswers::BadDate => error
      problem(error.message)
    end

    private

    def describe(payee, app)
      {
        name: payee.name,
        direction: payee.direction,
        payments: payee.count,
        **{total: payee.total, smallest: payee.smallest, typical: payee.typical, largest: payee.largest}.transform_values { |money| amount(money) },
        first_on: payee.first_on.iso8601,
        last_on: payee.last_on.iso8601,
        merchant_category_code: payee.shop_kind,
        shop_type: ShopType.for_code(payee.shop_kind)&.key,
        accounts: payee.accounts.map { |account| HiddenNumbers.hide(account.name) },
        categories: payee.categories.map do |category, count|
          {name: sorted_name(category, app), kind: category.kind, uncategorised: category.uncategorised?, payments: count}
        end
      }
    end
  end
end
