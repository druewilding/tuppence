# Rules that an AI app added, changed or removed, all in one go. It's kept so that the owner can see what was done, and undo it.
#
# Its `rules` are as it left them, or as they were if it removed them. One that it changed also has how it was `before`.
class RuleChange < ApplicationRecord
  KINDS = %w[added changed removed].freeze
  # The most rules in one go.
  MOST = 200
  # What's kept about each rule, which is enough to put it back. Its id settles which of two rules wins.
  KEPT = %w[id words shop_type category_id currency at_least_minor_units at_most_minor_units money_in_too whole_words rule_change_id].freeze

  belongs_to :user
  # The ones it added or changed that are still as it left them. If the owner changes one, it's theirs, and if an app does, it's in that change.
  has_many :category_rules, dependent: :nullify

  scope :newest_first, -> { order(id: :desc) }
  scope :undoable, -> { where(undone_at: nil).and(where(kind: "removed").or(where(id: CategoryRule.select(:rule_change_id)))) }
  # The latest few, and every one that can still be undone, however old.
  scope :worth_showing, ->(latest) { where(id: newest_first.limit(latest).pluck(:id)).or(undoable).newest_first }

  validates :kind, inclusion: {in: KINDS}
  validates :app_name, presence: true

  class << self
    # Adds rules that aren't saved yet, and sorts everything with them. Returns nil, and changes nothing, unless they're
    # all valid. Each one says what's wrong with it.
    def add(rules, user:, app_name:)
      transaction(requires_new: true) do
        change = create!(user:, app_name:, kind: "added", rules: [])
        raise ActiveRecord::Rollback unless save_all(rules, change)

        CategorySorter.new(user).call
        change.update!(rules: rules.map { |rule| rule.slice(*KEPT) })
        change
      end
    end

    # Saves rules that are there already and have been given new details, in this order, and sorts everything again. Like `add`, it's all or nothing.
    def change(rules, user:, app_name:)
      transaction(requires_new: true) do
        before = rules.map { |rule| KEPT.index_with { |name| rule.attribute_in_database(name) } }
        change = create!(user:, app_name:, kind: "changed", rules: [])
        raise ActiveRecord::Rollback unless save_all(rules, change)

        CategorySorter.new(user).call
        change.update!(rules: rules.zip(before).map { |rule, was| {**rule.slice(*KEPT), "before" => was} })
        change
      end
    end

    # The ids of the movements that each rule would have if they were all saved, whether they're new or changed. Returns nil unless they're all
    # valid. It saves them and takes that back again, so it's always right about which rule wins. CategorySorter explains `names`.
    def preview(rules, user:, names: nil)
      found = nil
      transaction(requires_new: true) do
        change = create!(user:, app_name: "Preview", kind: "added", rules: [])
        # Changes first, as one may make room for a new rule.
        saved = save_all(rules.partition(&:persisted?).flatten, change)
        found = CategorySorter.new(user, names:).tally.values_at(*rules.map(&:id)) if saved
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

    private

    # Tries them all, to find every problem at once.
    def save_all(rules, change) = rules.map { |rule| rule.update(user: change.user, rule_change: change) }.all?
  end

  def added? = kind == "added"

  def removed? = kind == "removed"

  # Whether there's anything left to undo.
  def undoable? = undone_at.nil? && (removed? || category_rules.any?)

  # Takes away the rules it added, or puts back the ones it changed or removed. Returns how many. A rule whose category has gone
  # can't go back. If there's another like one of them by now, it returns nil and changes nothing, so that it can be undone later.
  def undo
    transaction do
      reload(lock: true)
      next 0 unless undoable?

      count = case kind
      when "added" then take_away_what_it_added
      when "changed" then put_back_what_it_changed
      when "removed" then put_back_what_it_removed
      end
      update!(undone_at: Time.current) if count
      count
    end
  end

  private

  def take_away_what_it_added
    category_rules.to_a.tap { |rules| self.class.take_away(rules, user) }.size
  end

  # The last one first, as an earlier one may have had its words.
  def put_back_what_it_changed
    left = category_rules.index_by(&:id)
    back = rules.reverse.filter_map do |kept|
      rule, before = left[kept["id"]], kept["before"]
      next unless rule && user.accounts.exists?(before["category_id"])

      rule.update(before) ? rule : blocked_by([rule])
    end
    open_again(back)
    CategorySorter.new(user).call
    back.size
  end

  def put_back_what_it_removed
    back = rules.map { |rule| CategoryRule.new(user:, **rule) }.select(&:category)
    blocked = back.reject(&:valid?)
    blocked_by(blocked) if blocked.any?

    back.each(&:save!)
    open_again(back)
    CategorySorter.new(user).call
    back.size
  end

  # These rules belong to the changes they came from again. One of those may have been undone while they were away, and it has something to undo now.
  def open_again(rules)
    user.rule_changes.where(id: rules.filter_map(&:rule_change_id)).update_all(undone_at: nil)
  end

  # Takes back anything it has undone so far, which makes `undo` return nil.
  def blocked_by(rules)
    errors.add(:base, "There's already a rule for #{rules.map(&:title).to_sentence}. Remove it first, or undo what added it, then try again.")
    raise ActiveRecord::Rollback
  end
end
