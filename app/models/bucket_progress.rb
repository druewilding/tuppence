# How full a bucket is. Only money in the goal's own currency counts, as nothing is ever converted.
class BucketProgress
  attr_reader :goal, :saved

  # `totals` is what's in it, with one amount for each currency.
  def initialize(goal, totals)
    @goal = goal
    @saved = totals.find { |total| total.currency == goal.currency } || goal.with(minor_units: 0)
    @others = totals.any? { |total| total.currency != goal.currency }
  end

  # From 0 to 1.
  def share = saved.minor_units.fdiv(goal.minor_units).clamp(0.0, 1.0)

  # Rounded down, so that it's never 100 too early.
  def percent = (saved.minor_units * 100 / goal.minor_units).clamp(0, 100)

  def still_to_save = goal.with(minor_units: [goal.minor_units - saved.minor_units, 0].max)

  def reached? = still_to_save.zero?

  # Whether it also has money that doesn't count.
  def others? = @others
end
