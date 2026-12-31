# How a plan is going for one of its accounts: what the money is for, what's still to come and what's done. It only reads
# the plan, and gets every sum from PlanProgress.
class PlanSummary
  # What the slices of the doughnut are called, in the order they're shown. They're the names in the plan itself, and what's
  # put aside is shown separately. A slice always has the same colour.
  GROUPS = PlanLine::KINDS.merge("savings" => "Savings", "bucket" => "Savings", "unexpected" => "Unexpected", "buffer" => "Buffer").freeze

  # A line and how far it has come. `arriving` is whether it's this account's half of a line in another one.
  Row = Data.define(:line, :done, :arriving) do
    def name
      return line.name unless arriving

      "#{coming_in? ? "From" : "To"} #{line.account.name}"
    end

    # A minus in a plan turns it around: money that's expected here, or a transfer that goes the other way.
    def coming_in? = arriving ? !done.planned.negative? : done.planned.negative?

    # Whether it's under everyday spending or putting aside, with how much of it has been used.
    def used_bit_by_bit? = !arriving && %w[category bucket savings unexpected buffer].include?(line.kind)

    # What's still to be paid, or to arrive.
    def still = done.still.abs

    # What has left so far. If the owner ticked it off but Tuppence hasn't seen it, that's all that was planned, unless it's used
    # or put aside a bit at a time, as that's let go instead.
    def gone
      return done.used unless done.ticked && done.payments.empty? && !used_bit_by_bit?

      done.planned.with(minor_units: done.planned.minor_units * done.times)
    end

    # The payments for it that haven't left the account yet. They count towards the plan, but nobody has been paid.
    def expected = done.payments.select(&:expected)

    # Whether all of it has really been paid, or the owner says so.
    def paid? = done.finished? && expected.empty?

    # What it takes out of this account by payday, or has taken so far if the plan's over. It leaves out everyday spending
    # that went over, as that's already in its own category.
    def cost(over:)
      return over ? done.planned : done.still if line.kind == "bucket"

      spent = gone - done.extra
      money = over ? spent : spent + done.still
      arriving ? -money : money
    end

    # How much of what was planned has been used, from 0 to 1, for drawing.
    def share
      return done.used.positive? ? 1.0 : 0.0 unless done.planned.positive?

      done.used.minor_units.fdiv(done.planned.minor_units).clamp(0.0, 1.0)
    end
  end

  # Whether everything that had to be paid from these accounts has been, and there was something. It isn't if any are short.
  def self.all_paid?(summaries) = summaries.any?(&:paid_any?) && summaries.none? { |summary| summary.to_pay.any? || summary.expected_payments.any? || summary.left.negative? }

  attr_reader :account

  def initialize(plan, account)
    @plan = plan
    @account = account
  end

  def left = @plan.left(account)

  # Everything the money goes to by payday: what's been paid, what's still to be paid, and what's left. Money that comes in
  # makes the whole bigger, so it isn't a slice. Once the plan's over, spending that nothing in it was for is a slice too.
  def doughnut
    names = GROUPS.values.uniq
    costs = rows.map { |row| [GROUPS.fetch(row.line.kind), row.cost(over: @plan.over?)] }.select { |_, money| money.positive? }.group_by(&:first)
    parts = names.each.with_index(1).filter_map do |name, colour|
      Doughnut::Part.new(name:, money: costs[name].map(&:last).reduce(:+), colour:) if costs[name]
    end
    parts << (@plan.over? ? Doughnut::Part.new(name: "Everything else", money: @plan.progress.unplanned(account)) : Doughnut::Part.new(name: "Spare", money: left))
    Doughnut.new(parts)
  end

  # Amounts that are used or put aside a bit at a time, until they're done, under the plan's own headings.
  def pots
    rows.select { |row| row.used_bit_by_bit? && !%w[buffer bucket].include?(row.line.kind) && !row.done.finished? && !row.coming_in? && (row.done.planned.positive? || row.done.payments.any?) }
      .sort_by { |row| [PlanLine::KINDS.keys.index(row.line.kind), row.line.id] }.group_by { |row| PlanLine::KINDS.fetch(row.line.kind) }
  end

  # What this plan puts in buckets from here.
  def buckets = rows.select { |row| row.line.kind == "bucket" && row.done.planned.positive? }.sort_by { |row| row.line.name }

  # What hasn't been paid yet, soonest first.
  def to_pay = unfinished.select { |row| to_be_paid?(row) }

  # What hasn't arrived yet, from other accounts in the plan or anywhere else.
  def to_arrive = unfinished.select(&:coming_in?)

  def paid_any? = finished.any? { |row| to_be_paid?(row) }

  def finished = by_date(rows.select { |row| row.done.finished? })

  # What has to be paid from this account, whether or not it has been.
  def payments = rows.select { |row| to_be_paid?(row) && (row.done.finished? || !row.done.still.zero?) }

  # What has been spent, or is about to be, but hasn't left the account yet.
  def expected_payments = @plan.expected_from(account)

  # Everything in the plan that this account pays, or that arrives in it.
  def rows = [*leaving, *arriving]

  private

  def to_be_paid?(row) = !row.coming_in? && !row.used_bit_by_bit?

  def leaving = @leaving ||= @plan.lines_for(account).map { |line| Row.new(line:, done: @plan.progress.leaving(line), arriving: false) }

  def arriving = @arriving ||= @plan.arriving_in(account).map { |line| Row.new(line:, done: @plan.progress.arriving(line), arriving: true) }

  def unfinished = by_date(rows.reject { |row| row.done.finished? || row.done.still.zero? })

  def by_date(some) = some.sort_by { |row| [row.line.due_on || Date.new(9999), row.line.id] }
end
