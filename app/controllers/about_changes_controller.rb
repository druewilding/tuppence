# Undoes what an AI app added to what the owner would like apps to know about them, or took out. The AI apps page lists them.
class AboutChangesController < ApplicationController
  def destroy
    back = connect_path(anchor: "about-you")
    return redirect_to(back, status: :see_other, notice: "Undone. It says what it did before.") if Current.user.about_changes.find(params[:id]).undo

    redirect_to back, status: :see_other, alert: "What's there has changed since then, so I can't undo that any more. You can change it yourself."
  end
end
