# The owner of this copy of Tuppence. There's only ever one, but everything belongs to a user all the same.
class User < ApplicationRecord
  has_many :passkeys, dependent: :destroy
  has_many :sessions, dependent: :destroy
  has_many :connected_apps, dependent: :destroy

  class AlreadyClaimed < StandardError; end
  class WrongCode < StandardError; end

  # Makes the owner and their first passkey, using up the setup code. All of it happens, or none of it does.
  # SQLite lets one transaction write at a time, so two people can't both get here first.
  def self.claim!(code:, passkey_handle:, passkey:)
    transaction do
      raise AlreadyClaimed if exists?
      raise WrongCode unless OneTimeCode.redeem(:setup, code)

      create!(passkey_handle:).tap { |user| user.passkeys.create!(passkey) }
    end
  end
end
