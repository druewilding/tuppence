# Undoes what an AI app did to the owner's rules. The Rules page lists it.
class RuleChangesController < ApplicationController
  def destroy
    change = Current.user.rule_changes.find(params[:id])
    count = change.undo
    return redirect_to(rules_path, status: :see_other, alert: change.errors[:base].first) unless count

    redirect_to rules_path, status: :see_other, notice: "Undone. #{what_happened(change, count)}"
  end

  private

  def what_happened(change, count)
    rules = helpers.pluralize(count, "rule")
    return "I've taken away #{rules}." if change.added?

    lost = change.rules.size - count
    unless change.removed?
      return "I've put #{rules} back how #{(count == 1) ? "it was" : "they were"}.#{" I left #{helpers.pluralize(lost, "other")} alone, as something has changed since." if lost.positive?}"
    end

    "I've put back #{rules}.#{" #{helpers.pluralize(lost, "rule")} couldn't go back, as the category has gone." if lost.positive?}"
  end
end
