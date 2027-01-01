# How a whole plan is going, as a walk over the hills from the day it started to payday, with a flag for each day something is
# paid. It only reads the plan, and gets every sum from its summaries. Places are percentages, from the left and from the top.
class PlanWalk
  # Room for Tuppence at both ends.
  FROM = 10
  TO = 90
  # Flags that would be closer than this are one flag, as they'd be on top of each other on a phone.
  APART = 7
  STEP = 2

  # Something that's paid, or should be, on one day.
  Stop = Data.define(:date, :name, :done)

  # `waiting` is how many of its stops haven't been paid.
  Flag = Data.define(:across, :down, :stops) do
    def waiting = stops.count { |stop| !stop.done }

    def done? = waiting.zero?
  end

  # What's to be paid first. `money` is for one time.
  Upcoming = Data.define(:name, :money, :date)

  # What's left of everyday spending in one currency, or what's been put aside.
  Pot = Data.define(:used, :left, :planned)

  def initialize(plan, summaries)
    @plan = plan
    @summaries = summaries
  end

  attr_reader :plan

  # Where Tuppence is. They wait at payday once the plan is over.
  def today = across(Date.current)

  # How high the ground is. It's the same hills for every plan.
  def down(across) = (56 + 7 * Math.sin(across / 11.0) + 4 * Math.sin(across / 5.5 + 1)).round(2)

  # The top of the hills between two places, for drawing.
  def ground(from = 0, to = 100)
    places = [from, *(0..100).step(STEP).select { |place| place > from && place < to }, to]
    "M" + places.map { |place| "#{place} #{down(place)}" }.join("L")
  end

  def flags
    @flags ||= stops.sort_by { |stop| [stop.date, stop.name] }.each_with_object([]) do |stop, groups|
      (groups.last && across(stop.date) - across(groups.last.first.date) < APART) ? groups.last << stop : groups << [stop]
    end.map { |some| across(some.first.date).then { |place| Flag.new(across: place, down: down(place), stops: some) } }
  end

  # Everything that has to be paid or moved, whichever account it's from. Something that's paid several times is one.
  def payments = @payments ||= @summaries.flat_map(&:payments)

  def payments_done = payments.count(&:paid?)

  def all_paid? = !@plan.over? && PlanSummary.all_paid?(@summaries)

  # The accounts that the plan doesn't fit, with how much they're short.
  def short = @plan.over? ? [] : @summaries.select { |summary| summary.left.negative? }.map { |summary| [summary.account, summary.left.abs] }

  # Something that's paid several times only says when it starts, so it's only next until then, or if another is expected.
  def next_payment
    row = payments.reject(&:paid?).select { |some| next_on(some) }.min_by { |some| [next_on(some), some.line.id] }
    return unless row

    money = row.expected.first&.money || ((row.done.way == "each") ? row.done.planned : row.still)
    Upcoming.new(name: row.name, money: money.abs, date: next_on(row))
  end

  def everyday = pots(leaving.select { |row| row.line.kind == "category" })

  # What the plan puts aside, and regular transfers to a savings account. It hasn't moved while it's only expected.
  def savings = pots(leaving.select { |row| row.line.kind == "savings" || savings_keys.include?(row.line.key) }) { |row| row.expected.map(&:money) }

  # What this plan puts in buckets, in each currency.
  def buckets = pots(leaving.select { |row| row.line.kind == "bucket" }).map(&:planned)

  private

  def across(date)
    share = (date - @plan.starts_on).to_f / [@plan.days - 1, 1].max
    (FROM + (TO - FROM) * share.clamp(0, 1)).round(2)
  end

  def due(row) = (row.line.due_on unless row.line.times > 1 && row.done.payments.any?)

  def next_on(row) = row.expected.first&.date || due(row)

  # What has been paid is on the day it was, what's expected is on the day the owner said, and anything else is on the day it's due, if that's known.
  def stops
    payments.flat_map do |row|
      paid = row.done.payments.map { |payment| Stop.new(date: payment.date, name: row.name, done: !payment.expected) }
      waiting = Stop.new(date: due(row), name: row.name, done: row.done.finished?) if due(row) && !(row.done.finished? && paid.any?)
      [*paid, *waiting]
    end
  end

  def leaving = @summaries.flat_map(&:rows).reject { |row| row.arriving || row.coming_in? }

  def savings_keys = @savings_keys ||= @plan.user.accounts.money.where(kind: "savings").ids.map { |id| "to:#{id}" }

  # One for each currency. A block gives the amounts of a row that count as left, though the plan has used them.
  def pots(rows)
    rows.group_by { |row| row.done.planned.currency }.sort_by { |currency, _| @plan.user.currency_order(currency) }.filter_map do |currency, some|
      waiting = block_given? ? some.flat_map { |row| yield(row) } : []
      used, left, planned, waiting = [some.map(&:gone), some.map(&:still), some.map { |row| row.line.total }, waiting].map { |amounts| amounts.sum(Money.new(minor_units: 0, currency:)) }
      used, left = used - waiting, left + waiting
      Pot.new(used:, left:, planned:) unless used.zero? && planned.zero?
    end
  end
end
