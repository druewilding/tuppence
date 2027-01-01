# Undoes what an AI app did to single payments. The To sort page lists it.
class SortingChangesController < ApplicationController
  def destroy
    change = Current.user.sorting_changes.find(params[:id])
    waiting = change.items.count { |item| !item["undone"] }
    count = change.undo
    return redirect_to(to_sort_index_path, status: :see_other, alert: "Those payments have changed since then, so I can't undo that any more.") if count.zero?

    left = waiting - count
    redirect_to to_sort_index_path, status: :see_other,
      notice: "Undone. I've put back #{helpers.pluralize(count, "payment")}.#{" #{helpers.pluralize(left, "payment")} changed since then, so I left #{(left == 1) ? "it" : "them"} alone." if left.positive?}"
  end
end
