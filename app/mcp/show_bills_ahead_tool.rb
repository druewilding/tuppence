# Lets AI apps see what's on the Bills ahead page. The sums are in BillsAhead, which knows every name, so any name in the answer comes from
# BillsAhead#shown_name instead.
class ShowBillsAheadTool < MCP::Tool
  extend ToolAnswers

  tool_name "show_bills_ahead"
  title "Bills ahead"
  description <<~TEXT.squish
    Shows the owner's quarterly and yearly bills for the year to come, which are easy to forget: about when each is due, what to expect it to cost, and what they come to in a year and each month. Each currency is by itself.
    Use it when they ask which bills are coming up, when a big one such as insurance is due, which months are expensive, or what to put aside for their bills, and to draw a chart of those.
    Weekly and monthly bills aren't here, as every plan has them already.
    It's worked out from what they've paid before, so days and amounts are only about right. Say so, and never that a bill is certain.
    expected_amount is the most it has cost lately if it varies, or what it cost at the same time the year before if it goes with the seasons, which same_as says.
    Those in maybe were only paid once, about a year ago, and don't count in any total. They may not be bills at all, so ask instead of guessing.
    If nothing is here, that doesn't prove that no bills are coming: something yearly has to be paid twice before Tuppence is sure of it.
    If a bill they mention isn't here, the bank may call it something vague, such as a payment service. Look for it with find_payments by its amount or time of year, and offer to name it. It doesn't say whether a bill is in their plan. Look at show_plan for that, if they let you, before saying that one isn't planned for.
    Only talk about saving up for these if the owner brings it up, and don't keep coming back to it.
    When they do, go by putting_aside, and never work it out yourself: per_month covers a whole year of bills, if to_start_with is in the bucket from the beginning.
    They can start with less. Then there won't be enough for some of the first bills, which they'd pay as they do now, so say so, kindly.
    The bucket's money should be in the account that the bills are paid from, or they'd have to move it there in time. If that's several accounts, ask what suits them.
    Look at list_buckets first, in case they have a bucket for it, and only make or change one with change_buckets once they've said yes.
    Never add currencies together or convert between them.
  TEXT

  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema(
    type: "object",
    properties: {currency: {type: "string", enum: Money::DECIMAL_PLACES.keys, description: "Only this currency (ISO 4217). Leave it out for all of them"}},
    additionalProperties: false
  )

  BILL = {
    name: ToolAnswers::NAME,
    own_name: ToolAnswers::OWN_NAME,
    category: {type: "string"},
    account: {type: "string", description: "The account it was paid from last time"},
    due_on: {type: "string", format: "date", description: "About when it's due"},
    expected_amount: ToolAnswers::AMOUNT,
    last_amount: ToolAnswers::AMOUNT,
    last_paid_on: {type: "string", format: "date"},
    page: ToolAnswers::PAGE
  }.freeze

  output_schema(
    **object(
      currencies: {
        type: "array",
        items: object(
          currency: {type: "string"},
          page: ToolAnswers::PAGE,
          per_year: ToolAnswers::AMOUNT.merge(description: "What a year of bills comes to"),
          putting_aside: {
            anyOf: [
              object(
                per_month: ToolAnswers::AMOUNT.merge(description: "What to put aside with each new plan, once a month, to cover a year of bills"),
                to_start_with: ToolAnswers::AMOUNT.merge(description: "What there has to be already, for that to be enough for every bill in time")
              ),
              {type: "null"}
            ],
            description: "Null if there are no bills to put anything aside for"
          },
          bills: {
            type: "array",
            description: "The first to come is first. A quarterly bill is here four times",
            items: object(
              **BILL,
              every: {type: "string", enum: BillsAhead::PER_YEAR.keys},
              late: {type: "boolean", description: "True if that day has been, and Tuppence hasn't seen it paid. It can still be on its way"},
              same_as: {type: ["string", "null"], format: "date", description: "The day of the earlier payment that expected_amount comes from, if the bill goes with the seasons"}
            )
          },
          months: {
            type: "array",
            description: "What's due in each month, also when that's nothing, with the first month first",
            items: object(month: {type: "string", description: "Such as 2027-02"}, due: ToolAnswers::AMOUNT)
          },
          maybe: {type: "array", description: "Paid once, about a year ago, so they may come again", items: object(**BILL)}
        )
      },
      note: {type: ["string", "null"]}
    )
  )

  class << self
    def call(server_context:, currency: nil)
      app = connected_app(server_context)
      bills = BillsAhead.new(app.user, app:)
      shown = bills.currencies.select { |some| currency.nil? || some == currency }
      return answer_with(currencies: [], note: nothing_in(currency, bills.currencies)) if shown.empty?

      currencies = shown.map { |some| describe(bills, some, app) }
      hidden = currencies.any? { |some| [*some[:bills], *some[:maybe]].any? { |bill| bill[:name].nil? } }
      answer_with(currencies:, note: (ToolAnswers::HIDDEN_NOTE if hidden))
    end

    private

    def nothing_in(currency, used)
      return "Tuppence doesn't know of any quarterly or yearly bills yet. It has to see something yearly twice to be sure of it, or something quarterly three times." if used.empty?

      "Tuppence doesn't know of any quarterly or yearly bills in #{currency}, only in #{used.to_sentence}."
    end

    def describe(bills, currency, app)
      saving = bills.saving(currency)
      {
        currency:,
        page: page("bills-ahead?#{{currency:}.to_query}"),
        per_year: amount(bills.per_year(currency)),
        putting_aside: ({per_month: amount(saving.per_month), to_start_with: amount(saving.to_start_with)} if saving),
        bills: describe_all(bills, bills.all, currency, app) { |bill| {every: bill.rhythm.name, late: bill.late?, same_as: bill.year_before&.date&.iso8601} },
        months: (bills.months(currency).map { |month| {month: month.start.strftime("%Y-%m"), due: amount(month.money)} } if saving).to_a,
        maybe: describe_all(bills, bills.maybes, currency, app) { {} }
      }
    end

    # BillsAhead puts those on the same day in order of their names, which would say something about the hidden ones.
    def describe_all(bills, some, currency, app)
      some.select { |bill| bill.currency == currency }.sort_by { |bill| [bill.due_on, bills.shown_name(bill).to_s, bill.movement_id] }
        .map { |bill| {**describe_bill(bill, bills.shown_name(bill)), own_name: own_name(bill.called.own, app), **yield(bill)} }
    end

    def describe_bill(bill, name)
      {
        name:, category: HiddenNumbers.hide(bill.category.name), account: HiddenNumbers.hide(bill.account.name), due_on: bill.due_on.iso8601, expected_amount: amount(bill.money),
        last_amount: amount(bill.last.money), last_paid_on: bill.last.date.iso8601, page: page("shops/#{bill.movement_id}")
      }
    end
  end
end
