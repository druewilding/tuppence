module PlansHelper
  def plan_days(plan) = "#{long_date(plan.starts_on)} to #{long_date(plan.ends_on)}"

  # Its lines under their headings, leaving out empty ones.
  def plan_sections(plan, account)
    PlanLine::KINDS.group_by(&:last).filter_map do |title, kinds|
      lines = plan.lines_for(account).select { |line| kinds.map(&:first).include?(line.kind) }.sort_by { |line| [PlanLine::KINDS.keys.index(line.kind), line.due_on || Date.new(9999), line.id] }
      [title, lines] if lines.any?
    end
  end

  # What the script on the page needs to keep count.
  def plan_line_data(line, done)
    {plan_target: "line", account: line.account_id, to: line.to_account_id, exchange: line.exchange?.to_s, kind: line.kind, **plan_done_data(done)}.compact
  end

  # `extra` depends on what's typed, so the script works that out itself.
  def plan_done_data(done) = {way: done.way, enough: done.enough, seen: done.payments.size, used: (done.used - done.extra).minor_units}

  # What has come in for it so far.
  def plan_done_words(done)
    last = done.payments.last&.date&.strftime("%-d %B")
    if done.way == "pot" || (done.way == "whole" && !done.seen?)
      rest = done.over.zero? ? "#{done.unspent} left" : "#{done.over} over"
      safe_join(["#{done.used} so far, ", tag.span(rest, data: {plan_target: "rest", places: Money::DECIMAL_PLACES.fetch(done.used.currency), currency: done.used.currency})])
    elsif done.times > 1
      "#{done.payments.size} of #{done.times} done, the last on #{last}"
    else
      "Done on #{last}#{", #{done.used}" if done.used != done.planned}"
    end
  end

  # When it's due, and what it cost before.
  def plan_line_details(line)
    due = if line.due_on
      (line.times > 1) ? "From #{line.due_on.strftime("%-d %B")}" : "About #{line.due_on.strftime("%-d %B")}"
    end
    [due, line.price&.to_s].compact.join(" · ")
  end
end
