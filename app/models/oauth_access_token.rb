# What an app shows at /mcp, along with the refresh token it swaps for the next one. Only hashes are stored.
class OauthAccessToken < ApplicationRecord
  include Doorkeeper::Orm::ActiveRecord::Mixins::AccessToken

  belongs_to :connected_app

  after_create :forget_old_tokens

  # Doorkeeper calls this when the app disconnects, and when a code is used twice, which means someone may have
  # copied it. Either way, the whole connection ends.
  def revoke(*) = connected_app.destroy!

  # Doorkeeper calls this when the refresh token is swapped for a new one. The connection carries on.
  def revoke_refresh_token(*)
    update!(revoked_at: Time.current) unless revoked?
  end

  private

  # Used ones are kept for a while, to notice if they're used again.
  def forget_old_tokens
    connected_app.access_tokens.where(created_at: ..ConnectedApp::IDLE_LIMIT.ago).where.not(revoked_at: nil).delete_all
  end
end
