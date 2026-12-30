module ToSortHelper
  # How many payments have no category, for the menu.
  def to_sort_count = @to_sort_count ||= Current.user.movements.merge(Movement.uncategorised(Current.user)).count

  # What a payment can be sorted into. It's the same for all money out, and for all money in.
  def sorting_choices(movement)
    @sorting_choices ||= {}
    @sorting_choices[movement.kind] ||= options_for_select(category_choices(MovementForm.for(movement), none: "Choose a category"))
  end

  # What to start a rule for this payment with. Rules go by what the bank called it.
  def rule_words_for(movement) = rule_words(HiddenNumbers.hide(movement.bank_transactions.first&.payment&.description || movement.description))

  def sorted_message(movement) = "Put #{movement.description} in #{category_name(movement.category)}#{" as a refund" if movement.refund?}."
end
