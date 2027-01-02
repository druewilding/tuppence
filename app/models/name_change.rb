# The owner's own names that an AI app gave payments for them, all in one go. It's kept so that the owner can see it, and undo it.
#
# Each of its `items` has the payment's `movement_id`, and the owner's name for it `before` and `after`, which are nil if there's none. One
# that has been put back is marked as `undone`. If its new name ticked off an expected payment, `ticked_off` has the id of that. What the bank called it never changes.
class NameChange < ApplicationRecord
  # The most payments in one go.
  MOST = 100

  belongs_to :user
  # Who made it, unless that app has been disconnected since.
  belongs_to :connected_app, optional: true

  scope :newest_first, -> { order(id: :desc) }

  validates :app_name, presence: true

  # Something that can't be done, in words that can be shown.
  class Problem < StandardError; end

  # Takes names by the id of their payment, where nil takes one away. It does all of them or none, and raises a Problem if one can't be done.
  # Leaves out payments that are called that already, and returns nil if they all are.
  def self.make(app, names)
    app.user.with_lock do
      movements = load(app.user, names.keys)
      items = names.filter_map do |id, name|
        movement = movements[id]
        raise Problem, "One of those payments isn't here any more, or is a transfer now." unless movement&.bank_name

        before = movement.own_name
        # The bank's own name isn't another one, however it's written.
        next if before == (name unless name&.casecmp?(movement.bank_name))

        movement.give_own_name(name)
        {movement_id: id, before:, after: movement.own_name}
      end
      next if items.empty?

      # The owner may have been expecting something with that name.
      ticked_off = ExpectedPaymentFinder.new(app.user).call.to_h { |expected| [expected.movement_id, expected.id] }
      items.each { |item| item[:ticked_off] = ticked_off[item[:movement_id]] if ticked_off.key?(item[:movement_id]) }
      create!(user: app.user, connected_app: app, app_name: app.name, items:)
    end
  rescue ActiveRecord::RecordInvalid => error
    raise Problem, error.record.errors.full_messages.to_sentence
  end

  def self.load(user, ids) = user.movements.includes(entries: :account, bank_transactions: :account).where(id: ids).index_by(&:id)
  private_class_method :load

  # The payments that are still here, by their ids.
  def movements = @movements ||= self.class.send(:load, user, items.pluck("movement_id"))

  # Whether any of it can be undone. Names that the owner or another app has changed since stay as they are.
  def undoable? = items.any? { |item| as_it_left?(item) }

  # Puts back what's still as it left it, and returns how many that was. The owner is still expecting what those names ticked off.
  def undo
    user.with_lock do
      reload
      @movements = nil
      back, rest = items.partition { |item| as_it_left?(item) }
      next 0 if back.empty?

      back.each { |item| movements.fetch(item["movement_id"]).give_own_name(item["before"]) }
      expect_again(back)
      update!(items: back.map { |item| {**item, "undone" => true} } + rest, undone_at: Time.current)
      back.size
    end
  end

  private

  # Not if the owner has ticked it off themselves since.
  def expect_again(items)
    ticked_off = items.to_h { |item| [item["ticked_off"], item["movement_id"]] }.except(nil)
    user.expected_payments.where(id: ticked_off.keys, ticked_at: ..created_at).find_each do |expected|
      expected.untick(for_good: false) if expected.movement_id == ticked_off[expected.id]
    end
  end

  def as_it_left?(item)
    movement = movements[item["movement_id"]]
    !item["undone"] && !!movement&.bank_name && movement.own_name == item["after"]
  end
end
