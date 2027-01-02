# Undoes the notes that an AI app wrote. The Money page lists them.
class NoteChangesController < ApplicationController
  def destroy
    change = Current.user.note_changes.find(params[:id])
    waiting = change.items.count { |item| !item["undone"] }
    count = change.undo
    back = movements_path(anchor: "written")
    return redirect_to(back, status: :see_other, alert: "Those notes have changed since then, so I can't undo that any more.") if count.zero?

    left = waiting - count
    redirect_to back, status: :see_other,
      notice: "Undone. I've put back #{helpers.pluralize(count, "note")}.#{" #{helpers.pluralize(left, "note")} changed since then, so I left #{(left == 1) ? "it" : "them"} alone." if left.positive?}"
  end
end
