module HomeHelper
  # How things are going, in a sentence.
  def overview_words(overview)
    return "I look after your pennies. Tell me about your first account, and I'll start counting." if overview.lines.empty?
    return "Here's how your money is doing." unless overview.plan

    payday = overview_payday(overview.plan.days_left - 1)
    return "Your plan's on track, and #{payday}." if overview.short.empty?

    "Your plan is #{overview.short.map { |account, money| "#{money} short in #{account.name}" }.to_sentence}, and #{payday}."
  end

  # What's under an account's name on the home page.
  def overview_line_words(line)
    return line.account.kind_name unless line.left

    line.left.negative? ? "#{line.left.abs} short" : "#{line.left} spare"
  end

  private

  def overview_payday(days)
    case days
    when 0 then "payday is today"
    when 1 then "payday is tomorrow"
    else "there are #{days} days until payday"
    end
  end
end
