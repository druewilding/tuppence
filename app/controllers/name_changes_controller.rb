# Undoes the names that an AI app gave payments. The Money page lists them.
class NameChangesController < ApplicationController
  def destroy
    change = Current.user.name_changes.find(params[:id])
    waiting = change.items.count { |item| !item["undone"] }
    count = change.undo
    back = movements_path(anchor: "changes")
    return redirect_to(back, status: :see_other, alert: "Those names have changed since then, so I can't undo that any more.") if count.zero?

    left = waiting - count
    redirect_to back, status: :see_other,
      notice: "Undone. I've put back #{helpers.pluralize(count, "name")}.#{" #{helpers.pluralize(left, "name")} changed since then, so I left #{(left == 1) ? "it" : "them"} alone." if left.positive?}"
  end
end
