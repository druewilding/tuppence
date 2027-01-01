# Every payment that needs a category, from any month, so that the owner can sort them one at a time without making rules.
class ToSortController < ApplicationController
  # How many are on a page. As each one is sorted, the next one takes its place.
  MOST = 25
  # How many of the things that AI apps have done are on a page. Older ones are on the next, as they can still be undone.
  CHANGES = 10

  before_action :find_page

  def index
    @count = waiting.count
    # There are fewer pages as they're sorted, so an old address may be past the end.
    @last_page = [(@count / MOST.to_f).ceil, 1].max
    @page = [@page, @last_page].min
    @movements = waiting.offset((@page - 1) * MOST).limit(MOST).to_a
    find_changes
    @categories = Current.user.accounts.any_category.or(Current.user.accounts.unseen).index_by(&:id) if @changes.any?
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
      format.html { redirect_to here, status: :see_other, notice: helpers.sorted_message(form.movement) }
    end
  end

  private

  def find_page
    @page = params[:page].to_i.clamp(1, 1_000_000)
  end

  def find_changes
    changes = Current.user.sorting_changes.newest_first
    @last_changes_page = [(changes.count / CHANGES.to_f).ceil, 1].max
    @changes_page = params[:changes].to_i.clamp(1, @last_changes_page)
    @changes = changes.offset((@changes_page - 1) * CHANGES).limit(CHANGES).to_a
  end

  def here = to_sort_index_path(page: (@page if @page > 1))

  def waiting = Current.to_sort.newest_first.includes(entries: :account, bank_transactions: :account)

  # Takes the payment off the list without loading the page again, so that the owner keeps their place.
  def changes(movement)
    count = waiting.count
    following = waiting.offset(@page * MOST - 1).first
    [
      turbo_stream.remove("to-sort-#{movement.id}"),
      # If it's on the page already, Turbo doesn't add it twice.
      (turbo_stream.append("to-sort-list", partial: "to_sort/payment", locals: {movement: following}) if following),
      (turbo_stream.update("to-sort", partial: "to_sort/nothing") if count.zero?),
      (turbo_stream.update("to-sort-count", count.zero? ? "" : count.to_s) if Current.user.number_labels?),
      turbo_stream.update("to-sort-said", partial: "to_sort/sorted", locals: {movement:})
    ].compact
  end

  def start_again(problem) = redirect_to(here, status: :see_other, alert: problem)
end
