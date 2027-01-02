# Fills in a new plan from what the owner usually pays, and points out what they may have forgotten.
class PlanSuggestions
  # How many stretches of a month to look back over, to see what's usual, and how many of those something has to be in.
  MONTHS = 6
  ENOUGH_MONTHS = 3
  MONTH = 30
  # How many days more than that a plan can have and still be for one month, as some paydays are five weeks apart.
  LONG_MONTH = 5
  # Money sent abroad has to have happened this many times in the last half a year, and lately, to be likely to happen again.
  ENOUGH_EXCHANGES = 2
  LATELY = 62
  # How long after payday something can be and still be worth knowing about now.
  SOON = 14
  # How many things from last year to mention for each account.
  LAST_YEAR = 5

  # Something that isn't in the plan. `why` is when it's due, or when it last happened. `money` is for each time, and
  # `arriving_minor_units` is what would reach the other account if it has another currency.
  # `line` is what its line needs to be different from that, for what has been paid since this plan was made and comes off it.
  # `payment` is the latest one like it, unless it's from the last plan.
  Suggestion = Data.define(:key, :account, :name, :money, :due_on, :why, :regular_key, :to_account, :times, :repeats, :arriving_minor_units, :line, :payment) do
    def initialize(times: 1, repeats: false, arriving_minor_units: nil, line: {}, payment: nil, **) = super

    def total = money.with(minor_units: money.minor_units * times)
  end

  def initialize(plan)
    @plan = plan
    @user = plan.user
  end

  # Everything Tuppence expects before payday. What the owner decided for themselves comes from their last plan.
  def fill
    fill_from(accounts)
    # Money for a bucket can be in an account that isn't in the plan, such as savings.
    buckets.each { |bucket| bucket.amounts.map(&:account).reject { |account| account.closed? || accounts.include?(account) }.each { |account| put_in(bucket, account) } }
  end

  # The same for an account that joins a plan later. Only what leaves that account is new. Money that the others were already
  # sending there now arrives in it. If the owner said that it had been sent, it may be there already, so it isn't expected.
  def fill_in(account)
    @plan.lines.where(regular_key: "to:#{account.id}", to_account_id: nil).each { |line| line.update!(to_account: account, arrived: line.paid) }
    # What has been paid since the plan was made needs a line to come off, so it isn't history yet.
    @except = @plan.progress.movement_ids(account)
    fill_from([account])
  end

  # What isn't in the plan and hasn't been paid since, with what's left over from the last plan first, then
  # regular payments due soon after it, and then what was paid this time last year.
  def forgotten
    @forgotten ||= begin
      others = [*due_soon, *last_year].reject do |suggestion|
        [*@plan.saved_lines, *left_over].any? { |some| some.account == suggestion.account && suggestion.payment.planned_as?(some.regular_key, some.money, costs: suggestion.money) } ||
          @plan.progress.paid?(suggestion.account.id, suggestion.regular_key, suggestion.name, suggestion.money)
      end
      [*left_over, *others]
    end
  end

  # Adds one of the forgotten ones by its key. Gives nil if it's not there any more.
  def accept(key)
    suggestion = forgotten.find { |some| some.key == key }
    suggestion && add(kind: "other", **suggestion.to_h.slice(:account, :name, :money, :due_on, :regular_key, :to_account, :times, :repeats, :arriving_minor_units), **suggestion.line)
  end

  private

  # Everything that's expected to leave these accounts.
  def fill_from(some)
    regulars.select { |regular| some.include?(regular.account) }.each do |regular|
      days = regular.due(@plan.ends_on, today: @plan.starts_on)
      add(kind: regular.to_account ? "transfer" : "bill", account: regular.account, name: regular.called.short, money: regular.money_on(days.first), times: days.size, repeats: days.many?, due_on: days.first, regular_key: regular.key, to_account: regular.to_account) if days.any?
    end
    exchanges.select { |movement| some.include?(movement.leaving.account) }.each { |movement| add_exchange(movement) }
    some.each { |account| fill_everyday(account) }
  end

  def accounts = @plan.ordered_accounts

  def history = @history ||= RegularPayments.new(@user, accounts, today: @plan.starts_on, except: @except || [])

  def regulars = history.all

  def buckets = @plan.bucket_money.buckets

  # What a bucket gets from this account in a plan as long as this. Plans that last beyond today may have put some in already, as this one
  # takes over from those, so it only gets what's for the months after them.
  def for_bucket(bucket, account)
    earlier = @user.plans.where(ends_on: (@plan.starts_on + 1)..).where.not(id: @plan.id).where(id: BucketEntry.where(bucket:, account:).select(:plan_id)).to_a
    return times(bucket.monthly(account), months) if earlier.empty?

    from, to = earlier.map(&:starts_on).min, earlier.map(&:ends_on).max
    times(bucket.monthly(account), [months_between(from, @plan.ends_on) - months_between(from, to), 0].max)
  end

  def put_in(bucket, account)
    money = for_bucket(bucket, account)
    bucket.entries.create!(account:, plan: @plan, minor_units: money.minor_units, name: "With your plan", made_on: @plan.starts_on) if money.positive?
  end

  # What the plan has put in from this account already, if it wasn't in the plan until now.
  def fill_buckets(account)
    buckets.select { |bucket| bucket.monthly(account).positive? }.each do |bucket|
      add(kind: "bucket", account:, name: bucket.name, bucket:, money: @plan.bucket_entries.find_by(bucket:, account:, plan_line: nil)&.money || for_bucket(bucket, account))
    end
  end

  def add(account:, name:, kind:, money: nil, to_account: nil, **)
    to_account = nil unless accounts.include?(to_account)
    @plan.lines.create!(account:, name: name.truncate(200), kind:, to_account:, minor_units: money&.minor_units || 0, **)
  end

  # The latest time the owner sent money between two of these accounts that have different currencies, if they often do.
  def exchanges
    @user.movements.where(kind: "transfer", date: (@plan.starts_on << MONTHS)..).newest_first.includes(entries: :account)
      .select { |movement| [movement.leaving, movement.arriving].map(&:account).then { |both| both.uniq(&:currency).size == 2 && both.all? { |account| accounts.include?(account) } } }
      .group_by { |movement| [movement.leaving.account_id, movement.arriving.account_id] }.values
      .select { |some| some.size >= ENOUGH_EXCHANGES && some.first.date >= @plan.starts_on - LATELY }.map(&:first)
  end

  def add_exchange(movement)
    to = movement.arriving.account
    add(kind: "transfer", account: movement.leaving.account, to_account: to, name: "Send to #{to.name}", money: movement.leaving.money.abs, arriving_minor_units: movement.arriving.minor_units)
  end

  def fill_everyday(account)
    usual, leftover = usual_spending(account)
    usual.sort_by { |category, money| [-money.minor_units, category.name] }
      .each { |category, money| add(kind: "category", account:, name: category.name, category:, money: for_this_long(account, before(account, "category", category)) || times(money, months)) }
    fill_buckets(account)
    add(kind: "unexpected", account:, name: "Unexpected", money: for_this_long(account, before(account, "unexpected")) || times(leftover, months))
    add(kind: "savings", account:, name: "Savings", money: before(account, "savings"))
    add(kind: "buffer", account:, name: "Buffer", money: before(account, "buffer"))
  end

  # How many months of spending a plan needs.
  def months(plan = @plan) = months_between(plan.starts_on, plan.ends_on)

  def months_between(from, to) = [((to - from - LONG_MONTH) / MONTH).ceil, 1].max

  def times(money, number) = money.with(minor_units: (money.minor_units * number).round)

  # What was enough for the last plan, if this one were as long.
  def for_this_long(account, money) = money && times(money, Rational(months, months(previous(account))))

  def before(account, kind, category = nil) = previous(account)&.lines&.find { |line| line.account_id == account.id && line.kind == kind && line.category_id == category&.id }&.money

  # The last plan that had this account in it.
  def previous(account)
    (@previous ||= {}).fetch(account.id) { @previous[account.id] = @user.plans.where.not(id: @plan.id).where(id: PlanAccount.where(account:).select(:plan_id)).newest_first.first }
  end

  # What usually goes to each category in a month, apart from regular payments, and what goes on everything else.
  def usual_spending(account)
    regular = regulars.flat_map { |some| some.movement_ids }.to_set
    spent = history.payments.select { |payment| payment.account == account && payment.category&.category? && !regular.intersect?(payment.movement_ids) }
    first = history.payments.find { |payment| payment.account == account }&.date
    months = (1..MONTHS).map { |back| (@plan.starts_on - MONTH * back)...(@plan.starts_on - MONTH * (back - 1)) }.select { |days| first && first <= days.first }
    nothing = Money.new(minor_units: 0, currency: account.currency)
    return [{}, nothing] if months.size < ENOUGH_MONTHS

    in_each = ->(some) { months.map { |days| some.select { |payment| days.cover?(payment.date) }.sum(nothing, &:money) } }
    often, seldom = spent.group_by(&:category).partition { |category, some| !category.uncategorised? && in_each.call(some).count(&:positive?) >= ENOUGH_MONTHS }
    [often.to_h { |category, some| [category, middle(in_each.call(some))] }.select { |_, money| money.positive? }, middle(in_each.call(seldom.flat_map(&:last)))]
  end

  # The middle amount, or halfway between the middle two, rounded up to something that's easier to plan with.
  def middle(amounts)
    sorted = amounts.sort_by(&:minor_units)
    money = times(sorted[(sorted.size - 1) / 2] + sorted[sorted.size / 2], 0.5r)
    one = 10**Money::DECIMAL_PLACES.fetch(money.currency)
    step = (money.minor_units >= 100 * one) ? 10 * one : one
    money.with(minor_units: (money.minor_units + step - 1) / step * step)
  end

  # What the owner meant to pay from each account in its last plan, that hasn't been paid and isn't in this one.
  def left_over
    @left_over ||= accounts.flat_map do |account|
      last = previous(account)
      # Another plan can be newer, until this one is over.
      next [] unless last && last.created_at < @plan.created_at && last.ends_on >= @plan.starts_on - MONTH

      last.lines_for(account).select { |line| %w[bill other].include?(line.kind) && line.minor_units.positive? && !added_again?(line) }.filter_map { |line| left_of(line, last) }
    end
  end

  def left_of(line, last)
    needed, here = @plan.progress.still_needed(line, last)
    each = line.way == "each"
    needed = [needed - times_here(line, last), 0].max if each
    return if needed.zero?

    money, whole = [needed, needed + here].map { |sum| each ? line.money : line.money.with(minor_units: sum) }
    arriving = ->(part) { line.arriving_minor_units && (line.arriving_minor_units * Rational(part.minor_units, line.minor_units)).round }
    Suggestion.new(key: Digest::SHA256.hexdigest("left over:#{line.id}").first(16), account: line.account, name: line.name, money:, due_on: line.due_on,
      why: (each && needed > 1) ? "#{needed} × #{money} in your last plan that I haven't seen paid" : "In your last plan, and I haven't seen it paid",
      # If the other account isn't in this plan, this is how the line finds it again when it joins.
      regular_key: (line.to_account && !accounts.include?(line.to_account)) ? line.key : line.regular_key, to_account: line.to_account,
      times: each ? needed : 1, repeats: line.repeats, arriving_minor_units: arriving.call(money),
      line: {money: whole, times: each ? needed + here : 1, arriving_minor_units: arriving.call(whole)})
  end

  # Whether the owner has put it in this plan themselves.
  def added_again?(line)
    @plan.saved_lines.any? { |other| other.kind == "other" && other.account_id == line.account_id && (same_bill?(line, other) || line.name.casecmp?(other.name)) }
  end

  # Whether two lines are for the same regular payment. If the owner named it after one of them was made, that one still has the bank's words
  # for a key. The bank says those about other things too, so then they have to cost almost the same.
  def same_bill?(line, other)
    return false unless line.regular_key && other.regular_key
    return true if line.regular_key == other.regular_key

    [[line, other], [other, line]].any? do |unnamed, named|
      said = PaymentName.bank_part(named.regular_key, named.name)
      said && PaymentName.same_kind?(said, unnamed.regular_key)
    end && !other.minor_units.zero? && PlanProgress::ALMOST.cover?(line.minor_units.fdiv(other.minor_units))
  end

  # How many of a regular payment's days in this plan were in the last one too, as it was only a little late. The next one being here
  # doesn't mean that the last one was paid.
  def times_here(line, last)
    return 0 unless line.regular_key

    until_day = [last.ends_on, line.due_on].compact.max
    @plan.saved_lines.select { |other| other.kind == "bill" && other.account_id == line.account_id && same_bill?(line, other) && other.due_on }.sum do |other|
      months = regulars.find { |regular| regular.account == line.account && regular.key == other.regular_key }&.rhythm&.months
      (0...other.times).count { |number| (months ? other.due_on >> (months * number) : other.due_on + 7 * number) <= until_day }
    end
  end

  # Weekly and monthly ones are due soon after every payday, so they're no surprise.
  def due_soon
    regulars.reject { |regular| %w[week month].include?(regular.rhythm.name) }.filter_map do |regular|
      day = regular.due(@plan.ends_on + SOON, today: @plan.starts_on).first
      suggest(regular.latest, regular.money_on(day), due_on: day, why: "Due about #{long(day)}, every #{regular.rhythm.name}") if day
    end
  end

  # The biggest payments from a year before, that aren't regular as far as Tuppence can tell.
  def last_year
    known = regulars.map { |regular| [regular.account.id, regular.key] }.to_set
    days = ((@plan.starts_on << 12)..((@plan.ends_on + SOON) << 12))
    history.payments.select { |payment| days.cover?(payment.date) && payment.to_account.nil? && payment.category&.category? && !known.include?([payment.account.id, payment.key]) && !everyday?(payment) }
      .group_by { |payment| [payment.account, payment.key] }.values
      .map { |some| suggest(some.last, some.map(&:money).reduce(:+), why: some.many? ? "#{some.size} times around then last year, the last on #{long(some.last.date)}" : "Last year on #{long(some.last.date)}") }
      .group_by(&:account).sort_by { |account, _| accounts.index(account) }
      .flat_map { |_, some| some.max_by(LAST_YEAR) { |suggestion| suggestion.money.minor_units } }
  end

  # Whether the plan already has enough for it, in with the rest of its category.
  def everyday?(payment) = @plan.saved_lines.any? { |line| line.kind == "category" && line.account_id == payment.account.id && line.category_id == payment.category.id && payment.money.minor_units <= line.minor_units }

  def suggest(payment, money, why:, due_on: nil)
    Suggestion.new(key: Digest::SHA256.hexdigest([payment.account.id, payment.key].join(":")).first(16), account: payment.account, name: payment.called.short, money:, due_on:, why:, regular_key: payment.key, to_account: payment.to_account, payment:)
  end

  def long(date) = date.to_fs(:day)
end
