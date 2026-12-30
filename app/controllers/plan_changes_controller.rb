# Undoes what an AI app did to the owner's plan. The plan's own page lists it.
class PlanChangesController < ApplicationController
  def destroy
    change = PlanChange.where(plan: Current.user.plans).find(params[:id])
    count = change.undo
    redirect_to plan_path(change.plan), status: :see_other, notice: what_happened(count, change.parts.count { |item| !item.undone })
  end

  private

  def what_happened(count, stayed)
    return "There's nothing left to undo there." if count.zero?
    return "Undone." if stayed.zero?

    "Undone, apart from #{helpers.pluralize(stayed, "thing")} that #{(stayed == 1) ? "has" : "have"} changed since."
  end
end
