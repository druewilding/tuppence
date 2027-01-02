# Looks ahead day by day, to see whether an account in a plan runs out of money before payday. A plan that fits can still do that, if
# something is paid before the money for it arrives.
#
# It's only about what has a day: regular payments, transfers, other things, and what the owner says they've spent. Everyday spending
# doesn't have one, so it comes on top. Buckets don't count either, as their money is really there.
class PlanAhead
  # Owing money is what the others are for.
  KINDS = %w[current savings cash].freeze

  # The first day there isn't enough, by how much, and what's paid that day. `worst` is the most it's short by, and `worst_on` the first day
  # of that. `waiting` is what's meant to arrive, but may not be there by the first day.
  Short = Data.define(:account, :date, :money, :names, :worst_on, :worst, :waiting) do
    def worse_later? = worst_on > date

    # Whether everything would be fine if what's on its way came in time.
    def waiting_is_enough? = waiting.minor_units >= worst.minor_units
  end

  # Something that leaves the account, or arrives in it.
  Step = Data.define(:date, :money, :name)

  # The accounts that run short, with the soonest first.
  def self.short(plan, summaries) = plan.over? ? [] : summaries.filter_map { |summary| new(plan, summary).short }.sort_by { |short| [short.date, short.account.name] }

  def initialize(plan, summary)
    @plan = plan
    @summary = summary
  end

  # Nil if there's always enough.
  def short
    return if @plan.over? || !KINDS.include?(account.kind)

    days = lowest_each_day
    date, lowest = days.find { |_, money| money.negative? }
    return unless date

    worst_on, worst = days.min_by { |day, money| [money.minor_units, day] }
    Short.new(account:, date:, money: lowest.abs, names: going.select { |step| step.date == date }.map(&:name).uniq, worst_on:, worst: worst.abs, waiting: waiting(date))
  end

  private

  def account = @summary.account

  # What's in the account on each day that something leaves it, before anything arrives that day, as payments are often taken first
  # thing in the morning.
  def lowest_each_day
    going.group_by(&:date).sort.map do |date, _|
      gone = sum(going.select { |step| step.date <= date })
      here = sum(coming.select { |step| step.date && step.date >= Date.current && step.date < date })
      [date, @plan.balance(account) - gone + here]
    end
  end

  # What should have been paid by now can still go at any time. Something without a day is up to the owner, so it's left out.
  def going
    @going ||= begin
      expected = @summary.expected_payments.map { |some| Step.new(date: some.paid_on, money: some.money, name: some.name) }
      [*@summary.to_pay.flat_map { |row| steps(row) }.select(&:date), *expected].map { |step| step.with(date: [step.date, Date.current].max) }
    end
  end

  def coming = @coming ||= @summary.to_arrive.flat_map { |row| steps(row) }

  # Money that's late, comes too late or has no day.
  def waiting(date) = sum(coming.select { |step| step.date.nil? || step.date < Date.current || step.date >= date })

  # A row once for each time that's left.
  def steps(row)
    return [Step.new(date: row.line.due_on, money: row.still, name: row.name)] unless row.done.way == "each"

    days(row.line).last(row.done.times - row.done.payments.size).map { |day| Step.new(date: day, money: row.done.planned.abs, name: row.name) }
  end

  # A line only knows its first day. If it's paid exactly as many times as there are weeks or months until payday, those are the
  # days, and otherwise they're spread evenly.
  def days(line)
    first, times = line.due_on, line.times
    return [first] * times if first.nil? || times == 1

    last = [@plan.ends_on_in_database, first].max
    [->(number) { first + 7 * number }, ->(number) { first >> number }].each do |day|
      return (0...times).map(&day) if day.call(times - 1) <= last && day.call(times) > last
    end
    (0...times).map { |number| first + (last - first).to_i * number / (times - 1) }
  end

  def sum(steps) = steps.sum(Money.new(minor_units: 0, currency: account.currency), &:money)
end
