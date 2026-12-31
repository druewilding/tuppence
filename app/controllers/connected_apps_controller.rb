# The AI apps the owner has let in, which ConnectController lists.
class ConnectedAppsController < ApplicationController
  # Whether it sees the names of people, or only what looks like a business.
  def update
    connected_app = Current.user.connected_apps.find(params[:id])
    connected_app.update!(params.expect(connected_app: [:sees_names]))
    redirect_to connect_path, status: :see_other,
      notice: connected_app.sees_names? ? "#{connected_app.name} can see everyone's names now." : "I'm hiding who you've paid or been paid by from #{connected_app.name} now, unless it looks like a business."
  end

  def destroy
    connected_app = Current.user.connected_apps.find(params[:id])
    connected_app.destroy!
    redirect_to connect_path, status: :see_other, notice: "Disconnected #{connected_app.name}."
  end
end
