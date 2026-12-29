# The AI apps the owner has let in.
class ConnectedAppsController < ApplicationController
  def index
    @connected_apps = Current.user.connected_apps.active.includes(:application).order(last_used_at: :desc)
  end

  # Whether it sees the names of people, or only what looks like a business.
  def update
    connected_app = Current.user.connected_apps.find(params[:id])
    connected_app.update!(params.expect(connected_app: [:sees_names]))
    redirect_to connected_apps_path, status: :see_other,
      notice: connected_app.sees_names? ? "#{connected_app.name} can see everyone's names now." : "#{connected_app.name} only sees the names of businesses now."
  end

  def destroy
    connected_app = Current.user.connected_apps.find(params[:id])
    connected_app.destroy!
    redirect_to connected_apps_path, status: :see_other, notice: "Disconnected #{connected_app.name}."
  end
end
