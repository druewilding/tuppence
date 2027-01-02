# Lets AI apps see what's on the Trends page. The sums are in Trends, SpendingPace and PriceChange, which know every name, so
# any name in the answer comes from PayeeSummary instead. It also has the regular payments that haven't come, which the home page shows.
class ShowTrendsTool < MCP::Tool
  extend ToolAnswers

  HIDDEN_NOTE = "Some names are hidden, because they could be a person's. The owner can let you see them all, on Tuppence's AI apps page. " \
    "Until then, describe those by their category, amount and date, and don't guess who they are."

  # Nothing says whether there are any. An app could otherwise guess a hidden name, by expecting a payment with it and seeing if one goes away.
  NOT_COME_NOTE = "Any regular payment that hasn't come is left out of not_come if its name is hidden. The owner can see those on Tuppence's home page."

  class BadMonth < StandardError; end

  tool_name "show_trends"
  title "Trends"
  description <<~TEXT.squish
    Shows what's different about the owner's spending lately: this month so far beside a usual one, which categories went up or down in a whole month,
    regular bills with a new price, regular payments that haven't come when they should have, and money in and out for each month of the last year. Each currency is by itself.
    Use it when they ask what changed, whether they're spending more than usual, which bills have gone up, whether a bill is missing, if there are any surprises, or how their months compare, and to draw a chart of those.
    What's usual is the middle of the #{Trends::USUAL} whole months before, not an average, so something paid once a year doesn't count.
    what_changed is about the latest whole month, unless you ask for an earlier one. The month that isn't over is in this_month_so_far: compare spent with usual_by_now, never with a whole month.
    more and less only have the categories that differ enough to matter. To explain one, look at its biggest payment first, and then use find_payments for that category and month.
    A bill in new_prices is sure once it's been paid at least twice at the new price, or once if it's yearly. If it isn't sure, it cost the same every time until the latest payment, which may be a new price or only something extra once: say so, and don't count it in any total.
    A payment in not_come is clearly late, and Tuppence has looked since. Always mention those, whatever they asked: a direct debit may have failed or a card expired, but the owner may also have stopped it, so ask instead of guessing. It may still have been paid in a way that Tuppence can't see.
    If not_come is empty, that doesn't prove that everything has been paid, as Tuppence only says so when it's sure enough.
    Refunds come off what was spent. Transfers between the owner's own accounts don't count once they've said on Tuppence's Transfers page that they are transfers.
    Until then they look like money out of one account and into the other, usually without a category, so check for that before saying that they spent more.
    Only compare months that are whole. A new account can make it look as if they've started to spend more, and the latest payments may not have arrived yet.
    Say what changed, not whether it's good or bad: that's up to the owner.
    Never add currencies together or convert between them.
  TEXT

  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema(
    type: "object",
    properties: {
      currency: {type: "string", enum: Money::DECIMAL_PLACES.keys, description: "Only this currency (ISO 4217). Leave it out for all of them"},
      month: {type: "string", description: "The month that what_changed is about, such as 2026-11. It has to be over. The latest whole one if left out"}
    },
    additionalProperties: false
  )

  MONTH = {type: "string", description: "Such as 2026-11"}.freeze
  MAYBE_AMOUNT = {anyOf: [ToolAnswers::AMOUNT, {type: "null"}]}.freeze
  NAME = {type: ["string", "null"], description: "Null if it's hidden"}.freeze
  PAGE = {type: "string", description: "Where the owner can see this, once they've signed in"}.freeze

  # Every property is always there, though it may be null.
  def self.object(**properties) = {type: "object", properties:, required: properties.keys.map(&:to_s), additionalProperties: false}
  private_class_method :object

  COMPARED = {
    spent: ToolAnswers::AMOUNT.merge(description: "Less than zero if more was refunded than spent"),
    usual: ToolAnswers::AMOUNT,
    difference: ToolAnswers::AMOUNT.merge(description: "Less than zero if it's less than usual"),
    same_month_last_year: MAYBE_AMOUNT.merge(description: "Null if Tuppence doesn't know")
  }.freeze

  CHANGES = {
    type: "array",
    items: object(
      category: {type: "string"},
      **COMPARED,
      biggest_payment: {anyOf: [object(name: NAME, amount: ToolAnswers::AMOUNT, date: {type: "string", format: "date"}, page: PAGE), {type: "null"}]}
    )
  }.freeze

  output_schema(
    **object(
      currencies: {
        type: "array",
        items: object(
          currency: {type: "string"},
          page: PAGE,
          this_month_so_far: {
            anyOf: [
              object(month: MONTH, up_to: {type: "string", format: "date"}, spent: ToolAnswers::AMOUNT, usual_by_now: ToolAnswers::AMOUNT.merge(description: "What's usually spent by the same day of a month"), usual_by_the_end: ToolAnswers::AMOUNT),
              {type: "null"}
            ],
            description: "Null if there's nothing to compare it with"
          },
          what_changed: {
            anyOf: [
              object(month: MONTH, altogether: object(**COMPARED), more: CHANGES.merge(description: "More than usual, with the biggest difference first"), less: CHANGES.merge(description: "Less than usual, with the biggest difference first")),
              {type: "null"}
            ],
            description: "Null if Tuppence doesn't know enough whole months before it to say what's usual"
          },
          new_prices: {
            type: "array",
            description: "Regular payments that went up or down in the last year",
            items: object(
              name: NAME, category: {type: "string"}, before: ToolAnswers::AMOUNT, now: ToolAnswers::AMOUNT,
              since: {type: "string", format: "date", description: "When the new price was first paid"},
              sure: {type: "boolean", description: "False if it's only been paid once so far, so it may not be a new price"},
              difference_per_year: ToolAnswers::AMOUNT.merge(description: "How much more it costs per year if it stays at the new price. Less than zero if it went down"),
              page: PAGE
            )
          },
          not_come: {
            type: "array",
            description: "Regular payments that should have been here by now, whether or not they're in the owner's plan, with the one that has been due the longest first. Each is only here for about two weeks",
            items: object(
              name: {type: "string"}, category: {type: "string"},
              every: {type: "string", enum: RegularPayments::RHYTHMS.map(&:name), description: "How often it usually comes"},
              due_on: {type: "string", format: "date", description: "About when it should have come"},
              last_amount: ToolAnswers::AMOUNT, last_paid_on: {type: "string", format: "date"},
              page: PAGE
            )
          },
          months: {
            type: "array",
            description: "The last year, with the oldest first",
            items: object(month: MONTH, whole: {type: "boolean", description: "False for this month, which isn't over, and for the first one if Tuppence only knows part of it"}, in: ToolAnswers::AMOUNT, out: ToolAnswers::AMOUNT)
          },
          average_month: {anyOf: [object(in: ToolAnswers::AMOUNT, out: ToolAnswers::AMOUNT, left: ToolAnswers::AMOUNT), {type: "null"}], description: "Of the whole months. Null if there aren't enough"},
          categories: {
            type: "array",
            description: "What went to each category, with the biggest first",
            items: object(category: {type: "string"}, minor_units: {type: "array", items: {type: "integer"}, description: "One for each of months, in the same order, in the currency's smallest unit, such as øre or pence"})
          }
        )
      },
      note: {type: ["string", "null"]}
    )
  )

  class << self
    def call(server_context:, currency: nil, month: nil)
      app = connected_app(server_context)
      start = read_month(month) if month
      used = Trends.currencies(app.user)
      return answer_with(currencies: [], note: nothing_in(currency, used)) if used.empty? || (currency && used.exclude?(currency))

      missed = MissedBills.new(app.user, in_plan: true).all.group_by { |some| some.money.currency }
      currencies = (currency ? [currency] : used).map { |some| describe(app, some, start, missed.fetch(some, [])) }
      answer_with(currencies:, note: [note(currencies), (NOT_COME_NOTE unless app.sees_names?)].compact.join(" ").presence)
    rescue BadMonth => error
      problem(error.message)
    end

    private

    def read_month(text)
      start = MoneyMonth.parse_start(text) || raise(BadMonth, "A month needs to be written like 2026-01.")
      return start if start < Date.current.beginning_of_month

      raise BadMonth, "That month isn't over, so it can't be compared with whole ones. Leave month out, and look at this_month_so_far."
    end

    def nothing_in(currency, used)
      return "There's no money in or out here yet." if used.empty?

      "There's no money in or out in #{currency}, only in #{used.to_sentence}."
    end

    def note(currencies)
      named = currencies.flat_map { |some| [*some[:new_prices], *some[:what_changed]&.values_at(:more, :less)&.flatten&.filter_map { |change| change[:biggest_payment] }] }
      HIDDEN_NOTE if named.any? { |thing| thing[:name].nil? }
    end

    def describe(app, currency, start, missed)
      trends = Trends.new(app.user, currency:, month: start)
      # It can't go back to before Tuppence knew anything.
      known = trends.usual? && (start.nil? || trends.month == start)
      names = names_for(app, [trends.month, *missed.map(&:last_on)].min)
      {
        currency:,
        page: page("trends?#{{currency:, month: month_words(trends.month)}.to_query}"),
        this_month_so_far: describe_pace(SpendingPace.new(app.user, currency:)),
        what_changed: (describe_month(trends, names) if known),
        new_prices: PriceChange.all(app.user, currency:).map { |change| describe_price(change, names) },
        not_come: missed.select { |some| names[some.movement_id] }.map { |some| describe_missed(some, names) },
        months: trends.flows.map { |flow| {month: month_words(flow.start), whole: trends.whole?(flow), in: amount(flow.in), out: amount(flow.out)} },
        average_month: trends.average_flow&.then { |flow| {in: amount(flow.in), out: amount(flow.out), left: amount(flow.left)} },
        categories: trends.histories.map { |category, history| {category: HiddenNumbers.hide(category.name), minor_units: history.months.map { |some| some.money.minor_units }} }
      }
    end

    # What the app may call each payment since then, by the movement's id. New prices go back a year.
    def names_for(app, start) = PayeeSummary.new(app.user, days: [start, Date.current << 12].min.., show_names: app.sees_names?).names

    def describe_pace(pace)
      return unless pace.any?

      {month: month_words(pace.now.date), up_to: pace.now.date.iso8601, spent: amount(pace.now.spent), usual_by_now: amount(pace.now.usual), usual_by_the_end: amount(pace.days.last.usual)}
    end

    def describe_month(trends, names)
      more, less = [trends.more, trends.less].map { |changes| changes.map { |change| describe_change(change, names) } }
      {month: month_words(trends.month), altogether: compare(trends.altogether), more:, less:}
    end

    def compare(change)
      {spent: amount(change.money), usual: amount(change.usual), difference: amount(change.difference), same_month_last_year: (amount(change.last_year) if change.last_year)}
    end

    def describe_change(change, names)
      biggest = change.biggest
      {
        category: HiddenNumbers.hide(change.category.name), **compare(change),
        biggest_payment: ({name: names[biggest.movement_id], amount: amount(biggest.money), date: biggest.movement.date.iso8601, page: page("money/#{biggest.movement_id}/edit")} if biggest)
      }
    end

    def describe_price(change, names)
      {
        name: names[change.movement_id], category: HiddenNumbers.hide(change.category.name), before: amount(change.before), now: amount(change.now),
        since: change.since.iso8601, sure: change.sure?, difference_per_year: amount(change.extra_per_year), page: page("shops/#{change.movement_id}")
      }
    end

    def describe_missed(missed, names)
      {
        name: names[missed.movement_id], category: HiddenNumbers.hide(missed.category.name), every: missed.rhythm.name, due_on: missed.due_on.iso8601,
        last_amount: amount(missed.money), last_paid_on: missed.last_on.iso8601, page: page("shops/#{missed.movement_id}")
      }
    end

    def month_words(date) = date.strftime("%Y-%m")

    def page(path) = "#{Rails.configuration.x.root_url}/#{path}"
  end
end
