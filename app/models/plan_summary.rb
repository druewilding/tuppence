# How a plan is going for one of its accounts: what the money is for, what's still to come and what's done. It only reads
# the plan, and gets every sum from PlanProgress.
class PlanSummary
  # What the slices of the doughnut are called, in the order they're shown. A slice always has the same colour.
  GROUPS = {
    "bill" => "Regular payments",
    "transfer" => "Moving money",
    "other" => "Other things",
    "category" => "Everyday spending",
    "savings" => "Savings",
    "unexpected" => "Just in case",
    "buffer" => "Just in case"
  }.freeze

  # A line and how far it has come. `arriving` is whether it's money on its way here from another account.
  Row = Data.define(:line, :done, :arriving) do
    def name = arriving ? "From #{line.account.name}" : line.name

    # What's still to be paid, or to arrive.
    def still = arriving ? done.still : done.still.abs

    # How much of what was planned has been used, from 0 to 1, for drawing.
    def share
      return done.used.positive? ? 1.0 : 0.0 unless done.planned.positive?

      done.used.minor_units.fdiv(done.planned.minor_units).clamp(0.0, 1.0)
    end
  end

  attr_reader :account

  def initialize(plan, account)
    @plan = plan
    @account = account
  end

  def left = @plan.left(account)

  # What's left for each day until payday, counting today and payday itself. Rounded down, so that it lasts.
  def a_day
    left.with(minor_units: left.minor_units.div(@plan.days_left)) if left.positive? && @plan.days_left.positive?
  end

  # Everything the money goes to by payday: what's been paid, what's still to be paid, and what's left. Money that comes in
  # makes the whole bigger, so it isn't a slice.
  def doughnut
    names = GROUPS.values.uniq
    costs = rows.map { |row| [GROUPS.fetch(row.line.kind), cost(row)] }.select { |_, money| money.positive? }.group_by(&:first)
    parts = names.each.with_index(1).filter_map do |name, colour|
      Doughnut::Part.new(name:, money: costs[name].map(&:last).reduce(:+), colour:) if costs[name]
    end
    parts << Doughnut::Part.new(name: "Left", money: left) unless @plan.over?
    Doughnut.new(parts)
  end

  # Amounts to spend from, a bit at a time.
  def pots = rows.select { |row| row.line.way == "pot" && row.line.kind != "buffer" && !row.done.finished? && !coming_in?(row) && (row.done.planned.positive? || row.done.payments.any?) }

  # What hasn't been paid yet, soonest first.
  def to_pay = by_date(payments.reject { |row| row.done.finished? || row.done.still.zero? })

  # What hasn't arrived yet, from other accounts in the plan or anywhere else.
  def to_arrive
    by_date([*rows.select { |row| coming_in?(row) }, *arriving].reject { |row| row.done.finished? || row.done.still.zero? })
  end

  def finished = by_date([*rows, *arriving].select { |row| row.done.finished? })

  private

  def rows = @rows ||= @plan.lines_for(account).map { |line| Row.new(line:, done: @plan.progress.leaving(line), arriving: false) }

  def arriving = @arriving ||= @plan.arriving_in(account).map { |line| Row.new(line:, done: @plan.progress.arriving(line), arriving: true) }

  def payments = rows.select { |row| row.line.way != "pot" && !coming_in?(row) }

  # A minus in a plan is money that's expected.
  def coming_in?(row) = row.done.planned.negative?

  # Without everyday spending that went over, as that's already in its own category.
  def cost(row)
    done = row.done
    # The owner said it's done, but Tuppence hasn't seen how much it was.
    return done.planned.with(minor_units: done.planned.minor_units * done.times) if done.ticked && done.payments.empty?

    spent = done.used - done.extra
    @plan.over? ? spent : spent + done.still
  end

  def by_date(some) = some.sort_by { |row| [row.line.due_on || Date.new(9999), row.line.id] }
end
