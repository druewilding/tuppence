# Lets AI apps add and change the owner's buckets and move money between them, if the owner has said they may. BucketChange keeps what they did,
# so that the owner can undo it.
class ChangeBucketsTool < MCP::Tool
  extend BucketTools

  # Such as {account: "Everyday", minor_units: 100000, currency: "DKK"}.
  SUM = {account: {type: "string", description: "The name of the owner's account, from list_buckets"}, minor_units: {type: "integer", minimum: 0, maximum: 10**15}, currency: {type: "string", enum: Money::DECIMAL_PLACES.keys}}.freeze
  SUMS = {type: "array", minItems: 1, maxItems: BucketChange::MOST, items: {type: "object", properties: SUM, required: %w[account minor_units currency], additionalProperties: false}}.freeze
  # How much to have in a bucket, such as {minor_units: 400000, currency: "DKK"}.
  GOAL = {type: "object", properties: SUM.slice(:minor_units, :currency), required: %w[minor_units currency], additionalProperties: false}.freeze
  NAME = {type: "string", minLength: 1, maxLength: 60}.freeze

  tool_name "change_buckets"
  title "Change the buckets"
  description <<~TEXT.squish
    Adds buckets, changes their names, goals and monthly amounts, and moves money in, out and between them. It answers with all of the owner's buckets as they are now.
    A bucket is a label on money that's already in an account, so nothing moves at the bank. What's in one stays there past payday, and isn't spare or safe to spend until it's taken out.
    Use it when they want to put money aside for something, put more or less in, or use some. Look at list_buckets first. If they're saving up for something, use work_out_saving first too.
    Do what they asked for straight away, but if you'd have to choose the account, the amount or the name, suggest one and wait for them to say yes.
    If they say how much they need altogether, such as what a holiday costs, make that the goal. Then the Buckets page shows how full the bucket is. If it turns out to cost something else, change the goal.
    When they've used money from a bucket, or are about to, take it out of the bucket. Then it's spare again, and the payment comes out of that.
    Send everything that belongs together at once: if one part has a problem, nothing is changed.
    Afterwards, say what's in the bucket and what spare_in_plan is now. If that's less than zero, say that the plan no longer fits.
    The monthly amount starts with the owner's next plan. To change what the plan they're using puts in, use change_plan.
    It can't remove a bucket. The owner does that on the Buckets page, where they can also undo what you did.
  TEXT

  annotations read_only_hint: false, destructive_hint: true, idempotent_hint: false, open_world_hint: false

  input_schema(
    type: "object",
    properties: {
      add: {
        type: "array", minItems: 1, maxItems: BucketChange::MOST,
        items: {
          type: "object",
          properties: {
            name: NAME.merge(description: "What it's for, such as Holiday"),
            emoji: {type: "string", description: "One emoji that suits it"},
            goal: GOAL.merge(description: "How much they'd like to have in it altogether, if they've said. Only money in this currency counts towards it"),
            start: SUMS.merge(description: "What to put in now, which has to be in the account already"),
            monthly: SUMS.merge(description: "What each new plan puts in, for each month it lasts")
          },
          required: %w[name],
          additionalProperties: false
        }
      },
      change: {
        type: "array", minItems: 1, maxItems: BucketChange::MOST,
        items: {
          type: "object",
          properties: {
            id: {type: "integer", description: "From list_buckets"},
            name: NAME,
            emoji: {type: "string"},
            goal: GOAL.merge(description: "The new goal. Zero means it no longer has one"),
            monthly: SUMS.merge(description: "New monthly amounts. Zero stops it for that account. Accounts you leave out stay as they are")
          },
          required: %w[id],
          additionalProperties: false
        }
      },
      move: {
        type: "array", minItems: 1, maxItems: BucketChange::MOST,
        description: "Done in this order, after everything else. Each is in one account, so if the owner has moved real money between two accounts, take it out in one and put it in in the other",
        items: {
          type: "object",
          properties: {
            **SUM,
            minor_units: SUM[:minor_units].merge(minimum: 1),
            from_bucket: {type: "integer", description: "The id of the bucket it comes from. Leave it out for money that's spare"},
            to_bucket: {type: "integer", description: "The id of the bucket it goes to. Leave it out to make it spare again"}
          },
          required: %w[account minor_units currency],
          additionalProperties: false
        }
      }
    },
    additionalProperties: false
  )

  output_schema(**BucketTools::SCHEMA)

  class << self
    def call(server_context:, add: [], change: [], move: [])
      explaining_problems do
        app = bucket_app(server_context)
        refuse("say what to add, change or move") if [add, change, move].all?(&:empty?)
        BucketChange.make(app) do |recorder|
          add.each { |details| recorder.add(name: details[:name], emoji: details[:emoji], goal: goal(details), monthly: sums(app.user, details[:monthly]), start: sums(app.user, details[:start]).reject { |_, money| money.zero? }) }
          change.each { |details| change_bucket(recorder, app.user, details) }
          move.each { |details| move_money(recorder, app.user, details) }
        end
        buckets_answer(app.user)
      rescue BucketChange::Problem => error
        refuse(hide_in_names(error.message, [*add, *change].pluck(:name), app.user))
      end
    end

    private

    def change_bucket(recorder, user, details)
      refuse("say what to change about the bucket with the id #{details[:id]}") unless details.keys.intersect?(%i[name emoji goal monthly])
      recorder.change(bucket_with(user, details[:id]), details: {**details.slice(:name, :emoji), **(details.key?(:goal) ? {goal: goal(details)} : {})}, monthly: sums(user, details[:monthly]))
    end

    def goal(details) = details[:goal]&.then { |goal| Money.new(**goal.slice(:minor_units, :currency)) unless goal[:minor_units].zero? }

    def move_money(recorder, user, details)
      from, to = details.values_at(:from_bucket, :to_bucket).map { |id| bucket_with(user, id) if id }
      refuse("each move needs a from_bucket, a to_bucket or both") unless from || to
      refuse("from_bucket and to_bucket can't be the same") if from == to
      account, money = sum(user, details, closed: (closed_account(user, details[:account], from) if from && to.nil?))
      recorder.move(money, account:, from:, to:)
    end

    def bucket_with(user, id) = user.buckets.includes(:amounts).find_by(id:) || refuse("there's no bucket with the id #{id}. Use list_buckets to see them")

    def sums(user, some)
      pairs = some.to_a.map { |details| sum(user, details) }
      refuse("each account can only be there once for a bucket") if pairs.map(&:first).uniq!
      pairs.to_h
    end

    # One that a bucket still says it has something in, so that it can be taken out.
    def closed_account(user, name, bucket) = BucketMoney.new(user).accounts(bucket).find { |account| account.closed? && HiddenNumbers.hide(account.name).casecmp?(name.squish) }

    def sum(user, details, closed: nil)
      account = closed || find_accounts(user, [details[:account]]).first
      refuse("#{HiddenNumbers.hide(account.name)} is in #{account.currency}, not #{details[:currency]}. Ask the owner how much it is in #{account.currency}") if account.currency != details[:currency]
      [account, Money.new(minor_units: details[:minor_units], currency: account.currency)]
    end

    # Only the names, as amounts can look like account numbers. The longest go first, as one can be part of another.
    def hide_in_names(text, names, user)
      names = [*names, *user.buckets.pluck(:name), *user.accounts.money.pluck(:name)].compact.map(&:squish).reject(&:empty?)
      names.uniq.sort_by { |name| -name.size }.reduce(text) { |words, name| words.gsub(name) { HiddenNumbers.hide(name) } }
    end

    def refuse(words) = raise(BucketTools::BadChange, "Nothing was changed: #{words}.")
  end
end
