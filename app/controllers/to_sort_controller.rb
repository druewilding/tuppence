# Every payment without a category, from any month, so that the owner can sort them one at a time without making rules.
class ToSortController < ApplicationController
  # How many to show at once. As each one is sorted, the next one takes its place.
  MOST = 100

  def index
    @movements = waiting.limit(MOST).to_a
    @count = waiting.count
  end

  def update
    movement = Current.user.movements.by_hand.find_by(id: params[:id])
    return start_again("That payment isn't here any more.") unless movement
    return start_again("That payment is a transfer now, so it doesn't need a category.") if movement.kind == "transfer"
    return start_again("Choose a category first.") if params[:category_id].blank?

    form = MovementForm.for(movement)
    form.category_id = params[:category_id]
    return start_again(form.errors.full_messages.to_sentence) unless form.save

    respond_to do |format|
      format.turbo_stream { render turbo_stream: changes(form.movement) }
      format.html { redirect_to to_sort_index_path, status: :see_other, notice: helpers.sorted_message(form.movement) }
    end
  end

  private

  def waiting = Current.user.movements.merge(Movement.uncategorised(Current.user)).newest_first.includes(entries: :account, bank_transactions: :account)

  # Takes the payment off the list without loading the page again, so that the owner keeps their place.
  def changes(movement)
    count = waiting.count
    following = waiting.offset(MOST - 1).first
    [
      turbo_stream.remove("to-sort-#{movement.id}"),
      # If it's on the page already, Turbo doesn't add it twice.
      (turbo_stream.append("to-sort-list", partial: "to_sort/payment", locals: {movement: following}) if following),
      (turbo_stream.update("to-sort", partial: "to_sort/nothing") if count.zero?),
      turbo_stream.update("to-sort-count", count.zero? ? "" : count.to_s),
      turbo_stream.update("to-sort-said", partial: "to_sort/sorted", locals: {movement:})
    ].compact
  end

  def start_again(problem) = redirect_to(to_sort_index_path, status: :see_other, alert: problem)
end
