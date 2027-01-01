# Lets AI apps help the owner save up for something, by working out how much to put aside each payday. It changes nothing.
class WorkOutSavingTool < MCP::Tool
  extend BucketTools

  tool_name "work_out_saving"
  title "Work out how to save up for something"
  description <<~TEXT.squish
    Works out how much to put aside now and every payday to have enough for something by a certain day, and which accounts have room for it in the plan. It changes nothing.
    Use it whenever the owner mentions something they'd like to do or buy later, such as "I want to go on holiday in July and it'll cost about 12000 kr", even if they don't mention buckets. Never work it out yourself.
    Look at list_buckets too, in case they have a bucket for it already. If so, give what's in that as already_saved, and use its goal as the cost if they don't say another.
    Then suggest a bucket, with a short name such as "Holiday" the cost as its goal, and the amount for each month. Say how that fits in with their plan in each account that could do it, and ask which one to use.
    If no account has room, say so, and offer a smaller amount over a longer time, or to find room in the plan.
    Only make it with change_buckets once they've said yes.
  TEXT

  annotations read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false

  input_schema(
    type: "object",
    properties: {
      cost_minor_units: {type: "integer", minimum: 1, maximum: 10**15, description: "What it will cost altogether, in the currency's smallest unit, such as øre or pence"},
      already_saved_minor_units: {type: "integer", minimum: 0, maximum: 10**15, description: "What there is for it already, such as in a bucket. Leave it out if there's nothing"},
      currency: {type: "string", enum: Money::DECIMAL_PLACES.keys},
      by: {type: "string", format: "date", description: "The day they need the money. If they only said a month, use its first day"}
    },
    required: %w[cost_minor_units currency by],
    additionalProperties: false
  )

  output_schema(
    type: "object",
    properties: {
      still_to_save: ToolAnswers::AMOUNT,
      times: {type: "integer", description: "How many times to put some aside before then: the first one, and each payday after it"},
      each_time: ToolAnswers::AMOUNT.merge(description: "How much each time, which is also the amount for each month. It's rounded up, so the last time may need less"),
      first_time: {type: "string", enum: %w[now with_next_plan], description: "'now' means putting the first amount in today, with start in change_buckets, as well as setting monthly. 'with_next_plan' means setting only monthly, as the owner needs a new plan today and that puts it in by itself"},
      paydays: {type: "array", items: {type: "string", format: "date"}, description: "The paydays after today and before they need it. Each one's new plan puts in the monthly amount"},
      accounts: {
        type: "array",
        description: "The open accounts with this currency, with the best ones first",
        items: {
          type: "object",
          properties: {
            name: {type: "string"},
            kind: {type: "string", enum: Account::MONEY_KINDS.keys},
            enough_now: {type: "boolean", description: "Whether the first amount fits, without the plan being short"},
            not_in_buckets: ToolAnswers::AMOUNT.merge(description: "What's there now that isn't in a bucket or about to leave"),
            spare_in_plan: ToolAnswers::AMOUNT.merge(description: "What the plan leaves by payday at the moment. Left out if the account isn't in a plan"),
            spare_afterwards: ToolAnswers::AMOUNT.merge(description: "What the plan would leave after the first amount. Less than zero if it doesn't fit")
          },
          required: %w[name kind enough_now not_in_buckets],
          additionalProperties: false
        }
      }
    },
    required: %w[still_to_save times each_time first_time paydays accounts],
    additionalProperties: false
  )

  class << self
    def call(server_context:, cost_minor_units:, currency:, by:, already_saved_minor_units: 0)
      explaining_problems do
        user = bucket_app(server_context).user
        day = read_day(by)
        raise BucketTools::BadChange, "That day needs to be after today, #{Date.current.iso8601}." unless day.future?
        raise BucketTools::BadChange, "That's too far away to work out. It needs to be in the next ten years." if day > BucketSaving::LONGEST.from_now

        cost, saved = [cost_minor_units, already_saved_minor_units].map { |minor_units| Money.new(minor_units:, currency:) }
        describe_saving(BucketSaving.new(user, cost:, by: day, saved:))
      end
    end

    private

    def describe_saving(saving)
      answer_with(
        still_to_save: amount(saving.still_to_save), times: saving.times, each_time: amount(saving.each), first_time: saving.starts_now? ? "now" : "with_next_plan",
        paydays: saving.paydays.map(&:iso8601), accounts: saving.places.map { |place| describe_option(place) }
      )
    end

    def describe_option(place)
      {
        name: HiddenNumbers.hide(place.account.name), kind: place.account.kind, enough_now: place.enough_now?, not_in_buckets: amount(place.free),
        **(place.spare ? {spare_in_plan: amount(place.spare), spare_afterwards: amount(place.spare_after)} : {})
      }
    end
  end
end
