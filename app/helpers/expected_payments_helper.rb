module ExpectedPaymentsHelper
  # How many the owner is waiting for, for the menu.
  def expected_count = @expected_count ||= Current.user.expected_payments.waiting.count

  def expected_bubble(expected) = expected.category ? category_bubble(expected.category) : bubble("⏳", tint: 1)

  def expected_details(expected)
    [expected.category&.name, expected.account.name, expected.paid_on.to_fs(:day), ("#{expected.made_by} added it" if expected.made_by)].compact.join(" · ")
  end

  # What it turned out to be.
  def arrived_details(expected)
    payment = expected.movement
    by = "#{expected.ticked_by} ticked it off" if expected.ticked_by
    ["#{payment.description}, #{payment.date.to_fs(:day)}", payment.money_entries.first.account.name, by].compact.join(" · ")
  end

  def expected_category_choices
    [["I'm not sure", ""], *Current.user.accounts.categories.where(kind: "spending").order(:name).map { |category| [category_choice(category), category.id] }]
  end
end
