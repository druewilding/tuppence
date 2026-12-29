# Rules that an AI app added or removed, all in one go. It's kept so that the owner can see what was changed, and undo it.
class RuleChange < ApplicationRecord
  KINDS = %w[added removed].freeze
  # The most rules in one go.
  MOST = 200
  # What's kept about each rule, which is enough to put it back.
  KEPT = %w[words category_id currency at_least_minor_units at_most_minor_units rule_change_id].freeze

  belongs_to :user
  # The ones it added that are still as they were. If the owner changes one, it's theirs.
  has_many :category_rules, dependent: :nullify

  scope :newest_first, -> { order(id: :desc) }

  validates :kind, inclusion: {in: KINDS}
  validates :app_name, presence: true

  class << self
    # Adds rules that aren't saved yet, and sorts everything with them. Returns nil, and changes nothing, unless they're
    # all valid. Each one says what's wrong with it.
    def add(rules, user:, app_name:)
      transaction(requires_new: true) do
        change = create!(user:, app_name:, kind: "added", rules: [])
        # Tries them all, to find every problem at once.
        raise ActiveRecord::Rollback unless rules.map { |rule| rule.update(user:, rule_change: change) }.all?

        CategorySorter.new(user).call
        change.update!(rules: rules.map { |rule| rule.slice(*KEPT) })
        change
      end
    end

    # The ids of the movements that each rule would have if they were all added. Returns nil unless they're all valid. It
    # adds them and takes them away again, so it's always right about which rule wins.
    def preview(rules, user:)
      found = nil
      transaction(requires_new: true) do
        found = rules.map { |rule| rule.movements.ids } if add(rules, user:, app_name: "Preview")
        raise ActiveRecord::Rollback
      end
      found
    end

    # Removes rules. What they'd sorted goes to the next rule that fits, or back to being uncategorised.
    def remove(rules, user:, app_name:)
      transaction do
        create!(user:, app_name:, kind: "removed", rules: rules.map { |rule| rule.slice(*KEPT) }).tap { take_away(rules, user) }
      end
    end

    # Sorts without them first, as a payment whose rule has gone looks like one that the owner sorted.
    def take_away(rules, user)
      CategorySorter.new(user, without: rules).call
      rules.each(&:destroy!)
    end
  end

  def added? = kind == "added"

  # Whether there's anything left to undo.
  def undoable? = undone_at.nil? && (!added? || category_rules.any?)

  # Takes away the rules it added, or puts back the ones it removed. Returns how many. A rule can't go back if its category
  # has gone, or there's another like it by now. It can only be undone once.
  def undo
    transaction do
      reload(lock: true)
      next 0 unless undoable?

      update!(undone_at: Time.current)
      next take_away_what_it_added if added?

      back = rules.count { |rule| user.category_rules.create(rule).persisted? }
      CategorySorter.new(user).call
      back
    end
  end

  private

  def take_away_what_it_added
    category_rules.to_a.tap { |rules| self.class.take_away(rules, user) }.size
  end
end
