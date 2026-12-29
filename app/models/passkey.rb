# The public half of a passkey. The private half never leaves the owner's device or password manager.
class Passkey < ApplicationRecord
  belongs_to :user
  has_many :sessions

  normalizes :name, with: ->(name) { name.squish }
  validates :name, presence: true, length: {maximum: 60}

  # Removes the passkey and signs out whatever signed in with it, except the session doing the removing.
  # Returns false, and changes nothing, if it's the only one left.
  def remove(keep_session: nil)
    transaction do
      next false if user.passkeys.where.not(id:).none?

      sessions.where.not(id: keep_session&.id).destroy_all
      destroy!
      true
    end
  end
end
