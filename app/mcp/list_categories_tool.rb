# Lets AI apps see the owner's categories, and how much is in each. The sums are in CategoryTotals.
class ListCategoriesTool < MCP::Tool
  extend ToolAnswers

  tool_name "list_categories"
  title "Categories"
  description <<~TEXT.squish
    Lists the categories Tuppence's owner sorts their money into, with how many payments are in each and what they add up to.
    Use it when they ask where their money goes, or before suggesting categories, so that you use the ones they have.
    Refunds come off what was spent. Transfers between the owner's own accounts are left out, once the owner has said
    on Tuppence's Transfers page that they are transfers. Until then they look like money out of one account and into the other.
  TEXT

  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema type: "object", properties: ToolAnswers::DAYS, additionalProperties: false

  output_schema(
    type: "object",
    properties: {
      categories: {
        type: "array",
        items: {
          type: "object",
          properties: {
            name: {type: "string"},
            emoji: {type: "string"},
            kind: {type: "string", enum: Account::CATEGORY_KINDS},
            uncategorised: {type: "boolean", description: "Whether this is where payments without a category are"},
            payments: {type: "integer"},
            totals: {type: "array", items: ToolAnswers::AMOUNT, description: "One for each currency. Spending is negative if more was refunded than spent"}
          },
          required: %w[name emoji kind uncategorised payments totals],
          additionalProperties: false
        }
      }
    },
    required: %w[categories],
    additionalProperties: false
  )

  class << self
    def call(server_context:, from: nil, to: nil)
      totals = CategoryTotals.new(connected_app(server_context).user, days: days(from, to))
      answer_with(categories: totals.map { |category, count, sums| describe(category, count, sums) })
    rescue ToolAnswers::BadDate => error
      problem(error.message)
    end

    private

    def describe(category, count, sums)
      {name: HiddenNumbers.hide(category.name), emoji: category.category_emoji, kind: category.kind, uncategorised: category.uncategorised?, payments: count, totals: sums.map { |money| amount(money) }}
    end
  end
end
