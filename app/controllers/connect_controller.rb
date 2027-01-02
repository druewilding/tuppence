# The AI apps that are connected to this copy of Tuppence, and how to connect another.
class ConnectController < ApplicationController
  before_action :require_ai_features
  before_action :load_apps

  def show
  end

  # How the apps talk to the owner.
  def update
    if Current.user.update(params.expect(user: [:ai_style, :ai_style_words]))
      redirect_to connect_path, status: :see_other, notice: "Saved. Your apps hear about it with my next answer."
    else
      render :show, status: :unprocessable_content
    end
  end

  private

  def load_apps
    @connected_apps = Current.user.connected_apps.active.includes(:application).order(last_used_at: :desc)
    @address = Rails.configuration.x.mcp_url
    @allowed_apps = Rails.configuration.x.tuppence.allowed_apps
    uri = URI.parse(@address)
    @only_on_this_computer = uri.host == "localhost"
    # Apps can only connect at the port I was told about, though the rest of the site works at any.
    @wrong_port = @only_on_this_computer && request.port != uri.port
  end
end
