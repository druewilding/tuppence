# An AI app that the owner let in. Everything it was given since then hangs off this one record, so removing it cuts
# the app off at once. Connecting the same app again, say from another computer, makes another.
class ConnectedApp < ApplicationRecord
  # How long an app stays connected without being used.
  IDLE_LIMIT = 90.days

  belongs_to :user
  belongs_to :application, class_name: "Doorkeeper::Application"
  has_many :access_grants, class_name: "OauthAccessGrant", dependent: :delete_all
  has_many :access_tokens, class_name: "OauthAccessToken", dependent: :delete_all

  # Leaves out any that were approved but never finished connecting.
  scope :active, -> { where(last_used_at: IDLE_LIMIT.ago.., id: OauthAccessToken.select(:connected_app_id)) }

  def self.start(user:, application:)
    tidy
    create!(user:, application:, last_used_at: Time.current)
  end

  # Clears away connections that can't be used any more.
  def self.tidy
    where(last_used_at: ..IDLE_LIMIT.ago).destroy_all
    where(created_at: ..1.hour.ago).where.not(id: OauthAccessToken.select(:connected_app_id)).destroy_all
  end

  # Whether it can still be used. An app taken out of the settings can't be.
  def active?
    last_used_at > IDLE_LIMIT.ago && Doorkeeper::OAuth::ClientIdMetadataDocument.url?(application.uid)
  end

  # Notes that it's in use, but not on every request.
  def used
    update!(last_used_at: Time.current) if last_used_at < 1.minute.ago
  end

  # Doorkeeper puts the site that vouches for the app in front of its name, as in "claude.ai: Claude Code".
  def name = application.name.split(": ", 2).last

  def site = URI.parse(application.uid).host
end
