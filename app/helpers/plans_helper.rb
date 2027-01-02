module PlansHelper
  # Things to say to an AI app about making a plan, or changing the one there is.
  ASKS = {
    make: ["Make me a plan until payday", "I've just been paid. What do I need to keep for bills?"],
    change: ["Can you move things around in my plan so that it all fits?", "Put €50 aside for presents until payday"]
  }.freeze

  def plan_days(plan) = "#{plan.starts_on.to_fs(:day)} to #{plan.ends_on.to_fs(:day)}"

  def plan_days_left(plan)
    days = plan.days_left - 1
    return "Payday is today." if days.zero?

    "#{pluralize(days, "day")} to go until payday."
  end

  # What to do before making the next plan. One that Tuppence hears about too late would come off the new one. `expected` is what the
  # owner has already told them about.
  def plan_first_words(expected)
    return "Tell me before you make this plan, with the day you paid, or it comes off it when it arrives." if expected.empty?

    "You've already told me about #{plan_forgotten_words(expected)}. Tell me about anything else before you make this plan, with the day you paid, or it comes off it when it arrives."
  end

  # How the whole plan is going, under its name.
  def plan_walk_words(walk)
    plan = walk.plan
    if plan.over?
      seen = ", with #{walk.payments_done} of its #{pluralize(walk.payments.size, "payment")} done" if walk.payments.any?
      return "This plan is finished. It went from #{plan.starts_on.to_fs(:day)} to #{plan.ends_on.to_fs(:day)}, and this is how it turned out#{seen}."
    end
    return "#{plan_days_left(plan)} Everything that had to be paid by then has been!" if walk.all_paid?

    done = plan_payments_words(walk.payments_done, walk.payments.size)
    return [plan_days_left(plan), [done, "it all fits"].compact.join(", and ").upcase_first + "."].join(" ") if walk.short.empty?

    short = walk.short.map { |account, money| "#{money} short in #{account.name}" }.to_sentence
    [plan_days_left(plan), ("#{done.upcase_first}." if done), "It's #{short}, so something needs to change."].compact.join(" ")
  end

  # Such as "Pounds needs more money by Thu 14 Jan 2027".
  def short_on_the_way_title(short) = "#{short.account.name} needs more money #{short.date.today? ? "today" : "by #{short.date.to_fs(:day)}"}"

  # Why, and what to do about it.
  def short_on_the_way_words(short)
    later = ", and #{short.worst} short by #{short.worst_on.to_fs(:day)}" if short.worse_later?
    why = "It'll be #{short.money} short when #{first_few_names(short.names)} #{short.names.one? ? "is" : "are"} due#{later}."
    return "#{why} Move some there #{short.date.today? ? "as soon as you can" : "before then"}." unless short.waiting_is_enough?

    "#{why} #{short.waiting} is still to come, so make sure enough of it gets there #{short.date.today? ? "as soon as it can" : "before then"}."
  end

  # What's paid on the days of one flag.
  def plan_flag_words(flag) = flag.stops.map { |stop| "#{stop.name}, #{"about " unless stop.done}#{stop.date.to_fs(:day)}" }.join("\n")

  # The first few, as there can be a lot.
  def plan_forgotten_words(forgotten) = first_few_names(forgotten.map(&:name).uniq)

  def first_few_names(names)
    names = [*names.first(3), "#{names.size - 3} more"] if names.size > 4
    names.to_sentence
  end

  # Nil if there's nothing to pay.
  def plan_payments_words(done, all)
    return if all.zero?
    return "#{pluralize(all, "payment")} to go" if done.zero?
    return "every payment is done" if done == all

    "#{done} of #{all} payments done"
  end

  # What the owner typed for these wasn't saved, or nil if all of it was.
  def plan_kept_words(plan) = ("I kept what an AI app changed while you had this page open: #{plan.kept.map(&:name).to_sentence}." if plan.kept.any?)

  def plan_change_state(change)
    return "undone" if change.undone_at

    "partly undone" if change.parts.any?(&:undone)
  end

  # What an AI app did to one line. `accounts` are the owner's, by id.
  def plan_change_words(item, accounts)
    line = item.after || item.before
    account = accounts[line["account_id"]]
    what = [line["name"], ("in #{account.name}" if account)].compact.join(" ")
    was, now = [item.before, item.after].map { |some| plan_amount_words(some, accounts) if some }
    case item.kind
    when "added" then "Added #{what}: #{now}"
    when "removed" then "Took out #{what}: #{was}"
    else "Changed #{what}: #{was} became #{now}"
    end
  end

  def plan_amount_words(line, accounts)
    account, to = accounts.values_at(line["account_id"], line["to_account_id"])
    return "an amount from an account you've removed" unless account

    money = Money.new(minor_units: line["minor_units"], currency: account.currency)
    arriving = Money.new(minor_units: line["arriving_minor_units"], currency: to.currency) if to && line["arriving_minor_units"]
    [("#{line["times"]} × " if line["times"] > 1), money, (" (#{arriving} arriving)" if arriving)].join
  end

  # Its lines under their headings, leaving out empty ones.
  def plan_sections(plan, account)
    PlanLine::KINDS.group_by(&:last).filter_map do |title, kinds|
      lines = plan.lines_for(account).select { |line| kinds.map(&:first).include?(line.kind) }.sort_by { |line| [PlanLine::KINDS.keys.index(line.kind), line.due_on || Date.new(9999), line.id] }
      [title, lines] if lines.any?
    end
  end

  # What a line still has to pay, or bring, and how many times.
  def plan_still_words(done)
    times = done.times - done.payments.size
    (done.way == "each" && times > 1 && !done.ticked) ? "#{times} × #{done.planned}" : done.still.to_s
  end

  # How far a line has come, for reading.
  def plan_preview_details(line, done, from: nil)
    how_far = if line.kind == "bucket"
      nil
    elsif done.payments.any? || !done.extra.zero?
      plan_done_words(done)
    elsif done.ticked
      "Done"
    end
    safe_join([from, (plan_line_details(line, done).presence unless from), how_far].compact, " · ")
  end

  # What the script on the page needs to keep count.
  def plan_line_data(line, done)
    {plan_target: "line", account: line.account_id, to: line.to_account_id, exchange: line.exchange?.to_s, kind: line.kind, **plan_done_data(done), **((line.kind == "bucket") ? {used: done.used.minor_units} : {})}.compact
  end

  # `extra` depends on what's typed, so the script works that out itself.
  def plan_done_data(done) = {way: done.way, enough: done.enough, seen: done.payments.size, used: (done.used - done.extra).minor_units}

  # What has come in for it so far.
  def plan_done_words(done)
    last = done.payments.last&.date&.to_fs(:day)
    if done.way == "pot" || (done.way == "whole" && !done.seen?)
      rest = done.over.zero? ? "#{done.unspent} left" : "#{done.over} over"
      safe_join(["#{done.used} so far, ", tag.span(rest, data: {plan_target: "rest", **currency_data(done.used.currency)})])
    elsif done.times > 1
      "#{done.payments.size} of #{done.times} done, the last on #{last}"
    elsif done.payments.last&.expected
      "Expected, but not here yet"
    else
      "Done on #{last}#{", #{done.used}" if done.used != done.planned}"
    end
  end

  # When it's due, unless `done` already says when it was, and what it cost before.
  def plan_line_details(line, done = nil)
    due = if line.due_on && !(done&.finished? && done.payments.any?)
      (line.times > 1) ? "From #{line.due_on.to_fs(:day)}" : "About #{line.due_on.to_fs(:day)}"
    end
    [due, line.price&.to_s].compact.join(" · ")
  end
end
