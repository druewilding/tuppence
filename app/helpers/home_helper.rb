module HomeHelper
  # How things are going, in a sentence.
  def overview_words(overview)
    return "I look after your pennies. Tell me about your first account, and I'll start counting." if overview.lines.empty?
    return overview.plan_to_follow ? "Your plan finished on #{overview.plan_to_follow.ends_on.to_fs(:day)}, so it's time for the next one." : "Here's how your money is doing." unless overview.plan
    return "Payday is today! Once your pay is here, it's time for your next plan." if overview.plan_to_follow && overview.short.empty?

    payday = overview_payday(overview.plan.days_left - 1)
    return "Your plan fits if you move some money in time, and #{payday}." if overview.short.empty? && overview.short_on_the_way.any?
    return "Your plan's on track, and #{payday}." if overview.short.empty?

    "Your plan is #{overview.short.map { |account, money| "#{money} short in #{account.name}" }.to_sentence}, and #{payday}."
  end

  # What's under an account's name on the home page.
  def overview_line_words(line)
    return line.account.kind_name unless line.left

    line.left.negative? ? "#{line.left.abs} short" : "#{line.left} spare"
  end

  # Such as "It usually comes every month, and was due about Tue 5 Jan 2027. The last one was 149.00kr on Sat 5 Dec 2026. Have you stopped it?"
  def missed_bill_words(missed)
    "It usually comes every #{missed.rhythm.name}, and was due about #{missed.due_on.to_fs(:day)}. The last one was #{missed.money} on #{missed.last_on.to_fs(:day)}. Have you stopped it?"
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
