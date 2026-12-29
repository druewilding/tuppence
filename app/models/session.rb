# A browser that's signed in. The browser has a random token in a cookie, and only a hash of it is stored here,
# so a copy of the database can't be used to sign in.
class Session < ApplicationRecord
  IDLE_LIMIT = 30.days

  belongs_to :user
  belongs_to :passkey, optional: true

  scope :active, -> { where(last_used_at: IDLE_LIMIT.ago..) }

  attr_reader :token

  def self.start(user:, device:, passkey: nil)
    where(last_used_at: ...IDLE_LIMIT.ago).delete_all
    token = SecureRandom.urlsafe_base64(32)
    create!(user:, device:, passkey:, token_digest: digest(token), last_used_at: Time.current).tap do |session|
      session.instance_variable_set(:@token, token)
    end
  end

  def self.find_by_token(token)
    active.find_by(token_digest: digest(token)) if token.present?
  end

  def self.digest(token) = Digest::SHA256.hexdigest(token)

  # Notes that it's in use, but not on every page. True if it did.
  def used
    last_used_at < 1.hour.ago && update!(last_used_at: Time.current)
  end
end
