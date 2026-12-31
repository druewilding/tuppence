# A form for adding a payment that has done its job. When the connection goes before the answer comes back, the owner can't
# know that it worked and sends it again, which mustn't add the payment twice. Each form has a key of its own
# (shared/_sent_once), and the digest says whether it has the same things in it.
class SentForm < ApplicationRecord
  AGAIN = "I already had that one, so I haven't added it twice."
  CHANGED = "I'd already added this, before you changed something here. Have a look at what I saved. If this is another one, press Add again."
  # How long somebody may take to send it again, in days.
  KEEP = 7

  belongs_to :user

  # Runs the block, which saves something and says whether it could, unless this form already has. Gives :saved or :invalid,
  # or, if it has, :again when it's the same and :changed when it isn't. SQLite lets one transaction write at a time, so the
  # same form can't get here twice at once.
  def self.once(user, key:, contents:)
    return yield ? :saved : :invalid if key.blank?

    digest = Digest::SHA256.hexdigest(contents.to_json)
    transaction do
      earlier = user.sent_forms.find_by(key:)
      next (earlier.digest == digest) ? :again : :changed if earlier
      next :invalid unless yield

      where(created_at: ...KEEP.days.ago).delete_all
      user.sent_forms.create!(key:, digest:)
      :saved
    end
  end
end
