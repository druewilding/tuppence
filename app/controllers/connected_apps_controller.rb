# The AI apps the owner has let in.
class ConnectedAppsController < ApplicationController
  def index
    @connected_apps = Current.user.connected_apps.active.includes(:application).order(last_used_at: :desc)
  end

  def destroy
    connected_app = Current.user.connected_apps.find(params[:id])
    connected_app.destroy!
    redirect_to connected_apps_path, status: :see_other, notice: "Disconnected #{connected_app.name}."
  end
end
