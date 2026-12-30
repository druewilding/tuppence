# The round numbers to mark up the side of a chart, such as 0, 2,000 and 4,000. They're minor units, like the chart's.
module AxisTicks
  # The most gaps there can be between them.
  GAPS = 5

  def self.between(lowest, highest)
    step = step_for((highest - lowest).fdiv(GAPS))
    ((lowest.fdiv(step).ceil)..(highest.fdiv(step).floor)).map { |times| times * step }
  end

  # The next one up of 1, 2, 5, 10, 20, 50 and so on.
  def self.step_for(size)
    return 1 if size <= 1

    tens = 10**Math.log10(size).floor
    [1, 2, 5, 10].map { |times| times * tens }.find { |step| step >= size }
  end
  private_class_method :step_for
end
