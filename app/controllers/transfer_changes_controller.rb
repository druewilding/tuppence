# Undoes what an AI app said about the owner's transfers. The Transfers page lists it.
class TransferChangesController < ApplicationController
  def destroy
    change = Current.user.transfer_changes.find(params[:id])
    if change.undo
      redirect_to transfers_path, status: :see_other, notice: "Undone."
    else
      redirect_to transfers_path, status: :see_other, alert: change.errors[:base].first
    end
  end
end
