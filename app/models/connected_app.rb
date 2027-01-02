# An AI app that the owner let in. Everything it was given since then hangs off this one record, so removing it cuts
# the app off at once. Connecting the same app again, say from another computer, makes another.
#
# `tuppence_version` is the version of Tuppence it connected to, or nil if that was before Tuppence kept it.
class ConnectedApp < ApplicationRecord
  # How long an app stays connected without being used.
  IDLE_LIMIT = 90.days

  belongs_to :user
  belongs_to :application, class_name: "Doorkeeper::Application"
  has_many :access_grants, class_name: "OauthAccessGrant", dependent: :delete_all
  has_many :access_tokens, class_name: "OauthAccessToken", dependent: :delete_all
  has_many :plan_changes, dependent: :nullify
  has_many :bucket_changes, dependent: :nullify
  has_many :sorting_changes, dependent: :nullify
  has_many :transfer_changes, dependent: :nullify
  has_many :name_changes, dependent: :nullify
  has_many :note_changes, dependent: :nullify
  has_many :about_changes, dependent: :nullify

  # The ones that work. That leaves out any that never finished connecting, whose app has been taken out of the
  # settings, or that connected when Tuppence was at another address. None do while the owner has AI features turned off.
  scope :active, -> {
    where(
      last_used_at: IDLE_LIMIT.ago..,
      user: User.where(ai_features: true),
      application: Doorkeeper::Application.where(uid: Rails.configuration.x.tuppence.allowed_apps),
      id: OauthAccessToken.where(revoked_at: nil, resource: Rails.configuration.x.mcp_url).select(:connected_app_id)
    )
  }

  def self.start(user:, application:)
    tidy
    create!(user:, application:, last_used_at: Time.current, tuppence_version: Rails.configuration.x.version)
  end

  # Clears away connections that can't be used any more.
  def self.tidy
    where(last_used_at: ..IDLE_LIMIT.ago).destroy_all
    where(created_at: ..1.hour.ago).where.not(id: OauthAccessToken.select(:connected_app_id)).destroy_all
  end

  def active? = self.class.active.exists?(id)

  # Whether the owner let it add, change and remove their rules.
  def manages_rules? = allowed?(McpEndpoint::RULES_SCOPE)

  # Whether the owner let it put single payments in categories.
  def sorts_payments? = allowed?(McpEndpoint::SORTING_SCOPE)

  # Whether the owner let it say what's a transfer, and use the accounts that Tuppence can't see.
  def manages_transfers? = allowed?(McpEndpoint::TRANSFERS_SCOPE)

  # Whether the owner let it make plans.
  def makes_plans? = allowed?(McpEndpoint::PLANS_SCOPE)

  # Whether the owner let it change the plan they're using.
  def changes_plans? = allowed?(McpEndpoint::CHANGE_PLANS_SCOPE)

  # Whether the owner let it look after their buckets.
  def manages_buckets? = allowed?(McpEndpoint::BUCKETS_SCOPE)

  # Whether the owner let it look after the payments they expect.
  def expects_payments? = allowed?(McpEndpoint::EXPECTED_SCOPE)

  # Whether it may see the owner's own names for payments.
  def sees_own_names? = allowed?(McpEndpoint::NAMES_SCOPE)

  # Whether it may give payments those names too. If it can't see everyone's, it could guess its way to a hidden one.
  def names_payments? = sees_own_names? && sees_names?

  # Whether it may see the owner's notes on payments, and write them.
  def writes_notes? = allowed?(McpEndpoint::NOTES_SCOPE)

  # Whether it may see what the owner would like apps to know about them, and change it.
  def knows_owner? = allowed?(McpEndpoint::ABOUT_SCOPE)

  # Notes that it's in use, but not on every request.
  def used
    update!(last_used_at: Time.current) if last_used_at < 1.minute.ago
  end

  # Doorkeeper puts the site that vouches for the app in front of its name, as in "claude.ai: Claude Code".
  def name = application.name.split(": ", 2).last

  def site = URI.parse(application.uid).host

  private

  def allowed?(scope) = access_tokens.where(revoked_at: nil).any? { |token| token.scopes.exists?(scope) }
end
