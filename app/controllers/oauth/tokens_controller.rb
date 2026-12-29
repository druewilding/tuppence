# Where apps swap a code for tokens, get new ones, and say goodbye. Doorkeeper does the checking.
class Oauth::TokensController < Doorkeeper::TokensController
  before_action :end_unusable_connection, only: :create

  # The same refresh token came twice at once.
  rescue_from Doorkeeper::Errors::InvalidGrantReuse do
    refresh_token_sent&.revoke
    refuse
  end

  # The owner removed the app while it was asking for a new token.
  rescue_from(ActiveRecord::RecordNotFound, ActiveRecord::InvalidForeignKey) { refuse }

  private

  # Each refresh token works once. Seeing one again means that someone may have copied it, and there's no telling
  # who's who, so the app has to be connected again.
  def end_unusable_connection
    token = refresh_token_sent
    token.revoke if token&.revoked? || token&.connected_app&.active? == false
  end

  def refresh_token_sent
    OauthAccessToken.by_refresh_token(params[:refresh_token].to_s) if params[:grant_type] == "refresh_token"
  end

  def refuse
    error = Doorkeeper::OAuth::ErrorResponse.new(name: :invalid_grant)
    headers.merge!(error.headers)
    render json: error.body, status: error.status
  end
end
