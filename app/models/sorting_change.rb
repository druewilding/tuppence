# Payments that an AI app put in a category, one by one, all in one go. It's kept so that the owner can see it, and undo it.
#
# Each of its `items` has the payment's `movement_id`, the category it's in `after`, and how it was `before`: its category, whether a rule
# chose that, and whether the owner has kept it from their rules. One that has been put back is marked as `undone`.
class SortingChange < ApplicationRecord
  # The most payments in one go.
  MOST = 100

  belongs_to :user
  # Who made it, unless that app has been disconnected since.
  belongs_to :connected_app, optional: true

  scope :newest_first, -> { order(id: :desc) }

  validates :app_name, presence: true

  # Something that can't be done, in words that can be shown.
  class Problem < StandardError; end

  class << self
    # Takes categories by the id of their payment. It does all of them or none, and raises a Problem if one can't be done. Leaves out payments
    # that are there already, and returns nil if they all are.
    def make(app, choices)
      app.user.with_lock do
        movements = app.user.movements.includes(entries: :account).where(id: choices.keys).index_by(&:id)
        items = choices.filter_map { |id, category| sort(movements[id], category) }
        create!(user: app.user, connected_app: app, app_name: app.name, items:) if items.any?
      end
    end

    private

    def sort(movement, category)
      raise Problem, "One of those payments isn't here any more, or is a transfer now." unless movement&.category
      return if movement.category == category

      before = {category_id: movement.category.id, by_rule: movement.category_rule_id.present?, kept_from_rules: movement.kept_from_rules}
      raise Problem, movement.errors.full_messages.to_sentence unless movement.sort_into(category)

      {movement_id: movement.id, before:, after: category.id}
    end
  end

  # The payments that are still here, by their ids.
  def movements = @movements ||= user.movements.includes(entries: :account, bank_transactions: :account).where(id: items.pluck("movement_id")).index_by(&:id)

  # Whether any of it can be undone. Payments the owner or another app has moved since stay where they are.
  def undoable? = items.any? { |item| as_it_left?(item) }

  # Puts back what's still as it left it, and returns how many that was. What a rule had sorted goes to whichever rule fits it now.
  def undo
    user.with_lock do
      reload
      @movements = nil
      back, rest = items.partition { |item| as_it_left?(item) }
      next 0 if back.empty?

      back.each { |item| put_back(item) }
      CategorySorter.new(user, only: back.pluck("movement_id")).call
      update!(items: back.map { |item| {**item, "undone" => true} } + rest, undone_at: Time.current)
      back.size
    end
  end

  private

  def as_it_left?(item)
    movement = movements[item["movement_id"]]
    !item["undone"] && !!movement && movement.category_rule_id.nil? && movement.category&.id == item["after"]
  end

  def put_back(item)
    movement, before = movements.fetch(item["movement_id"]), item["before"]
    # Its category may have been removed since.
    category = user.accounts.find_by(id: before["category_id"]) unless before["by_rule"]
    movement.sort_into(category || user.ledger_account(movement.kind)) || raise(ActiveRecord::RecordInvalid, movement)
    movement.update!(kept_from_rules: before["kept_from_rules"])
  end
end
