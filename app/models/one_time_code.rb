# A code that works once: for claiming a new copy of Tuppence, or for getting back in without a passkey.
# Only a hash is stored, so a code can't be read back. Each is 80 random bits, far too many to guess, so a fast
# hash is enough.
class OneTimeCode < ApplicationRecord
  PURPOSES = %w[setup recovery].freeze
  # Leaves out I, L, O and U, which are easy to misread.
  ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ".chars.freeze
  LENGTH = 16
  RECOVERY_CODES = 8

  validates :purpose, inclusion: {in: PURPOSES}

  scope :usable, -> { where(expires_at: nil).or(where(expires_at: Time.current..)) }
  # The ones the owner wrote down, rather than ones made on the server, which expire.
  scope :saved, -> { where(purpose: "recovery", expires_at: nil) }

  class << self
    # Makes a code and returns it. This is the only time it can be seen.
    def issue(purpose, expires_in: nil)
      code = Array.new(LENGTH) { ALPHABET.sample(random: SecureRandom) }.join
      create!(purpose:, digest: digest(code), expires_at: expires_in&.from_now)
      code.scan(/.{4}/).join("-")
    end

    # Makes a code on the server, in place of any earlier one.
    def issue_on_server(purpose, expires_in: 1.hour)
      transaction do
        where(purpose:).where.not(expires_at: nil).delete_all
        issue(purpose, expires_in:)
      end
    end

    # Makes a new set of recovery codes. The old ones stop working.
    def replace_saved
      transaction do
        saved.delete_all
        Array.new(RECOVERY_CODES) { issue(:recovery) }
      end
    end

    def valid_code?(purpose, code) = matching(purpose, code).exists?

    # Uses up a code. True if it was right, which it can only be once.
    def redeem(purpose, code) = matching(purpose, code).delete_all == 1

    private

    def matching(purpose, code) = usable.where(purpose:, digest: digest(code))

    # Forgives lower case, spaces, missing dashes and the letters that look like numbers.
    def digest(code)
      Digest::SHA256.hexdigest(code.to_s.upcase.gsub(/[^A-Z0-9]/, "").tr("OIL", "011"))
    end
  end
end
