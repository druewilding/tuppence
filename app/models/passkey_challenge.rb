# A random value that a device signs to prove it has a passkey. Each works once, for a few minutes, so a copied
# answer can't be sent again. They're kept here because a browser could bring back an old cookie.
class PasskeyChallenge < ApplicationRecord
  LIFETIME = 5.minutes

  def self.remember(challenge)
    where(created_at: ..LIFETIME.ago).delete_all
    create!(digest: digest(challenge))
  end

  # True the first time, if it hasn't expired.
  def self.use(challenge)
    challenge.present? && where(digest: digest(challenge), created_at: LIFETIME.ago..).delete_all == 1
  end

  def self.digest(challenge) = Digest::SHA256.hexdigest(challenge)
end
