# Looks ahead day by day, to see whether an account in a plan runs out of money before payday. A plan that fits can still do that, if
# something is paid before the money for it arrives.
#
# It's only about what has a day: regular payments, transfers, other things, and what the owner says they've spent. Everyday spending
# doesn't have one, so it comes on top. Buckets don't count either, as their money is really there.
class PlanAhead
  # Owing money is what the others are for.
  KINDS = %w[current savings cash].freeze

  # The first day there isn't enough, by how much, and what's paid that day. `worst` is the most it's short by, and `worst_on` the first day
  # of that. `waiting` is what's meant to arrive, but may not be there by the first day, and `waiting_is_enough` is whether everything up to
  # payday would be fine if it came in time.
  Short = Data.define(:account, :date, :money, :names, :worst_on, :worst, :waiting, :waiting_is_enough) do
    def worse_later? = worst_on > date

    def waiting_is_enough? = waiting_is_enough
  end

  # Something that leaves the account, or arrives in it.
  Step = Data.define(:date, :money, :name)

  # The accounts that run short, with the soonest first.
  def self.short(plan, summaries) = plan.over? ? [] : summaries.filter_map { |summary| new(plan, summary).short }.sort_by { |short| [short.date, short.account.name] }

  # `expected_days` is whether the days of expected payments can be told. If not, they've all left already as far as this goes, so the only
  # days it gives are the plan's own.
  def initialize(plan, summary, expected_days: true)
    @plan = plan
    @summary = summary
    @expected_days = expected_days
  end

  # Nil if there's always enough.
  def short
    return if @plan.over? || !KINDS.include?(account.kind)

    days = lowest_each_day
    date, lowest = days.find { |_, money| money.negative? }
    return unless date

    worst_on, worst = days.min_by { |day, money| [money.minor_units, day] }
    late = waiting(date)
    Short.new(account:, date:, money: lowest.abs, names: going.select { |step| step.date == date }.map(&:name).uniq, worst_on:, worst: worst.abs,
      waiting: late, waiting_is_enough: !(here_before(date) - sum(going) + late).negative?)
  end

  private

  def account = @summary.account

  # What's in the account on each day that something leaves it, before anything arrives that day, as payments are often taken first
  # thing in the morning.
  def lowest_each_day
    going.group_by(&:date).sort.map do |date, _|
      [date, here_before(date) - sum(going.select { |step| step.date <= date })]
    end
  end

  # What's in the account now, with what arrives before a day.
  def here_before(date)
    here = @plan.balance(account) + sum(coming.select { |step| step.date && step.date >= Date.current && step.date < date })
    @expected_days ? here : here - @plan.expected(account)
  end

  # What should have been paid by now can still go at any time. Something without a day is up to the owner, so it's left out, and so is
  # anything after payday.
  def going
    @going ||= begin
      expected = @expected_days ? @summary.expected_payments.map { |some| Step.new(date: some.paid_on, money: some.money, name: some.name) } : []
      [*@summary.to_pay.flat_map { |row| steps(row) }, *expected].select { |step| step.date && step.date <= payday }
        .map { |step| step.with(date: [step.date, Date.current].max) }
    end
  end

  def payday = @plan.ends_on_in_database

  def coming = @coming ||= @summary.to_arrive.flat_map { |row| steps(row) }

  # Money that's late, comes too late or has no day.
  def waiting(date) = sum(coming.select { |step| step.date.nil? || step.date < Date.current || step.date >= date })

  # A row once for each time that's left.
  def steps(row)
    return [Step.new(date: row.line.due_on, money: row.still, name: row.name)] unless row.done.way == "each"

    days(row).last(row.done.times - row.done.payments.size).map { |day| Step.new(date: day, money: row.done.planned.abs, name: row.name) }
  end

  # A line only knows its first day and how many times it's paid by payday, so the other days come from its rhythm. If that isn't known, or
  # doesn't fit before payday, this is careful: what's paid could be as soon as each week, and what arrives is spread evenly.
  def days(row)
    first, times = row.line.due_on, row.line.times
    return [first] * times if first.nil? || times == 1

    last = [payday, first].max
    evenly = (0...times).map { |number| first + (last - first).to_i * number / (times - 1) }
    rhythm = rhythm(row.line, last)
    return evenly if row.coming_in? && !rhythm

    days = (0...times).map(&rhythm || weekly(first))
    return days if days.last <= last

    row.coming_in? ? evenly : days.zip(evenly).map(&:min)
  end

  # Gives the day for each number, from 0. It's what Tuppence knows from earlier payments, or otherwise weekly or monthly if the line is paid
  # exactly as many times as there are weeks or months until payday. One that's left over from an earlier plan says nothing about this one.
  def rhythm(line, last)
    known = @plan.rhythm_of(line)
    return known.months ? monthly(line.due_on, known.months) : weekly(line.due_on) if known
    return if line.due_on < @plan.starts_on - PlanProgress::EARLIEST

    [weekly(line.due_on), monthly(line.due_on)].find { |day| day.call(line.times - 1) <= last && day.call(line.times) > last }
  end

  def weekly(first) = ->(number) { first + 7 * number }

  def monthly(first, months = 1) = ->(number) { first >> (months * number) }

  def sum(steps) = steps.sum(Money.new(minor_units: 0, currency: account.currency), &:money)
end
