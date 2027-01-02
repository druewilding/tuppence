# The AI apps that are connected to this copy of Tuppence, and how to connect another.
class ConnectController < ApplicationController
  # How many of the latest changes by apps to show.
  CHANGES = 20

  before_action :require_ai_features
  before_action :load_apps

  def show
  end

  # How the apps talk to the owner, or what the owner would like them to know. Each has its own form.
  def update
    if Current.user.update(about_untouched? ? choices.except(:about_owner) : choices)
      redirect_to connect_path, status: :see_other, notice: "Saved. Your apps hear about it with my next answer."
    else
      render :show, status: :unprocessable_content
    end
  end

  private

  def choices = params.expect(user: [:ai_style, :ai_style_words, :about_owner])

  # An app may have added something since the page was opened, which stays if the owner left theirs alone.
  def about_untouched?
    was = params.dig(:user, :about_owner_was)
    !was.nil? && User.normalize_value_for(:about_owner, choices[:about_owner].to_s) == User.normalize_value_for(:about_owner, was.to_s)
  end

  def load_apps
    @about_changes = Current.user.about_changes.newest_first.limit(CHANGES).to_a
    @connected_apps = Current.user.connected_apps.active.includes(:application).order(last_used_at: :desc)
    @address = Rails.configuration.x.mcp_url
    @allowed_apps = Rails.configuration.x.tuppence.allowed_apps
    uri = URI.parse(@address)
    @only_on_this_computer = uri.host == "localhost"
    # Apps can only connect at the port I was told about, though the rest of the site works at any.
    @wrong_port = @only_on_this_computer && request.port != uri.port
  end
end
