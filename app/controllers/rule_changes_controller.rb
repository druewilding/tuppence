# Undoes what an AI app did to the owner's rules. The Rules page lists it.
class RuleChangesController < ApplicationController
  def destroy
    change = Current.user.rule_changes.find(params[:id])
    count = helpers.pluralize(change.undo, "rule")
    redirect_to rules_path, status: :see_other, notice: change.added? ? "Undone. I've taken away #{count}." : "Undone. I've put back #{count}."
  end
end
