# The notes that an AI app wrote for the owner, all in one go. It's kept so that the owner can see it, and undo it.
#
# Each of its `items` has the id of a payment (`movement_id`) or of one that was still expected (`expected_id`), and its note `before` and
# `after`, which are nil if there's none. One that has been put back is marked as `undone`. A note that came with a new expected payment
# isn't here, as it goes when the owner stops expecting that.
class NoteChange < ApplicationRecord
  # The most notes in one go.
  MOST = 20

  belongs_to :user
  # Who made it, unless that app has been disconnected since.
  belongs_to :connected_app, optional: true

  scope :newest_first, -> { order(id: :desc) }

  validates :app_name, presence: true

  # Something that can't be done, in words that can be shown.
  class Problem < StandardError; end

  # Takes a list of [kind, id, note], where the kind is "movement" or "expected", and an empty note takes it away. It does all of them or
  # none, and raises a Problem if one can't be done. Leaves out notes that say that already, and returns nil if they all do.
  def self.make(app, notes)
    app.user.with_lock do
      items = notes.filter_map do |kind, id, text|
        thing = find(app.user, kind, id)
        after = Movement.normalize_value_for(:note, text)
        check(thing, after)
        before = thing.note
        next if before == after

        thing.rewrite_note(after)
        {"#{kind}_id": id, before:, after:}
      end
      create!(user: app.user, connected_app: app, app_name: app.name, items:) if items.any?
    end
  end

  def self.find(user, kind, id)
    found = (kind == "expected") ? user.expected_payments.where(removed_at: nil).find_by(id:) : user.movements.by_hand.find_by(id:)
    found || raise(Problem, (kind == "expected") ? "The owner isn't expecting a payment with the id #{id}." : "There's no payment with the id #{id}.")
  end
  private_class_method :find

  def self.check(thing, text)
    raise Problem, "A note can only have #{Noted::LONGEST} characters." if text && text.length > Noted::LONGEST
    # The app would write over something that it can't know about.
    raise Problem, "The note on the payment with the id #{thing.id} has a number in it that's hidden from you, so only the owner can change it." if thing.note && HiddenNumbers.any?(thing.note)
    # Apps can't read a transfer's note, which may have come from two payments.
    payment = thing.is_a?(ExpectedPayment) ? thing.movement : thing
    raise Problem, "The payment with the id #{payment.id} is a transfer now, so only the owner can change its note." if payment&.kind == "transfer"
    return if thing.note_together?

    raise Problem, "That payment has arrived, and has another note now. Its payment_id is #{thing.movement_id}: see what its note says with find_payments, and then write to that."
  end
  private_class_method :check

  # The payment each item is about, or the one that's still expected. Nil if it isn't here any more.
  def thing(item) = item["expected_id"] ? expected[item["expected_id"]] : movements[item["movement_id"]]

  # Whether any of it can be undone. Notes that have been changed since stay as they are.
  def undoable? = items.any? { |item| as_it_left?(item) }

  # Puts back what's still as it left it, and returns how many that was.
  def undo
    user.with_lock do
      reload
      @expected = @movements = nil
      back, rest = items.partition { |item| as_it_left?(item) }
      next 0 if back.empty?

      back.each { |item| thing(item).rewrite_note(item["before"]) }
      update!(items: back.map { |item| {**item, "undone" => true} } + rest, undone_at: Time.current)
      back.size
    end
  end

  private

  def movements = @movements ||= user.movements.includes(entries: :account, bank_transactions: :account).where(id: items.filter_map { |item| item["movement_id"] }).index_by(&:id)

  def expected = @expected ||= user.expected_payments.includes(:account, :movement).where(id: items.filter_map { |item| item["expected_id"] }).index_by(&:id)

  def as_it_left?(item)
    found = thing(item)
    !item["undone"] && !!found && found.note == item["after"] && found.note_together?
  end
end
