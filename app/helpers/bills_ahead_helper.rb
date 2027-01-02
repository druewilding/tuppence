module BillsAheadHelper
  # Such as "About Wed 3 Feb 2027, every year", with what it cost last time if that isn't what to expect.
  def bill_ahead_words(bill)
    day = bill.due_on.to_fs(:day)
    return "Maybe about #{day}. You paid it on #{bill.last.date.to_fs(:day)}" unless bill.sure?

    when_due = bill.late? ? "Was due about #{day}, and I haven't seen it yet" : "About #{day}, every #{bill.rhythm.name}"
    (bill.last.money == bill.money) ? when_due : "#{when_due}. It was #{bill.last.money} last time"
  end

  # Such as "These come to £1,200.00 a year, which is about £100 a month."
  def bills_per_year_words(per_year)
    "These come to #{per_year} a year, which is about #{about(per_year.with(minor_units: per_year.minor_units.ceildiv(12)))} a month."
  end

  # Each month with bills in it is a link to them, further down the page.
  def bills_chart_items(months)
    months.each_with_index.map do |month, place|
      month_column(month, place, name: month.start.strftime("%B %Y"), value: month.money.minor_units, amount: month.money.to_s, href: ("##{bills_month_id(month)}" if month.bills.any?))
    end
  end

  def bills_month_id(month) = month.start.strftime("%B-%Y").downcase

  # For the home page, where the plan is the one they're using, if there is one.
  def bill_soon_words(bill, plan)
    last = "It was #{bill.last.money} last time"
    return "#{last}." unless plan

    (bill.due_on > plan.ends_on) ? "#{last}, and it's due after your plan ends." : "#{last}, and it isn't in your plan."
  end
end
