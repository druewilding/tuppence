# What an AI app said about the owner's transfers, all in one go. It's kept so that the owner can see it, and undo it.
#
# Each answer is a TransferRule, just like the owner's own. Its `items` say what each one was about, as the rules go when they're undone.
class TransferChange < ApplicationRecord
  # The most answers in one go.
  MOST = 50

  belongs_to :user
  # Who made it, unless that app has been disconnected since.
  belongs_to :connected_app, optional: true
  # The ones that are still there. If the owner changes one, it's theirs.
  has_many :transfer_rules, dependent: :nullify

  scope :newest_first, -> { order(id: :desc) }

  validates :app_name, presence: true

  # Something that can't be done, in words that can be shown.
  class Problem < StandardError; end

  class << self
    # Takes whether each kind of transfer is one, by its TransferRule#key. It does all of them or none, and raises a Problem if one can't be done.
    def make(app, answers)
      app.user.with_lock do
        change = create!(user: app.user, connected_app: app, app_name: app.name, items: [])
        rules = add_rules(app.user, answers, transfer_change: change)
        join_all(app.user, rules)
        change.update!(items: rules.map { |rule| keep(rule) })
        change
      end
    end

    # The pairs that each answer is about, by its key: what would be joined up, or left alone. It adds the answers and takes them away again, so
    # it's always right about which payments go together.
    def preview(user, answers)
      # These have to be found before the answers are added, as the ones turned down aren't looked for after that.
      before = TransferFinder.new(user)
      refused = answers.reject { |_, accepted| accepted }.to_h { |key, _| [key, before.pairs_of(key)] }
      found = nil
      transaction(requires_new: true) do
        add_rules(user, answers)
        after = TransferFinder.new(user)
        found = answers.to_h { |key, _| [key, refused.fetch(key) { after.pairs_of(key) }] }
        raise ActiveRecord::Rollback
      end
      found
    end

    private

    def add_rules(user, answers, **details)
      answers.map do |key, accepted|
        names = %i[from_account_id to_account_id leaving_words arriving_words].zip(key).to_h
        raise Problem, "The owner has already said whether those are transfers, so only they can change it." if user.transfer_rules.exists?(names)

        rule = user.transfer_rules.new(accepted:, **names, **details)
        rule.save ? rule : raise(Problem, rule.errors.full_messages.to_sentence)
      end
    end

    # TransferFinder carries on without a pair that it can't join, but then an app would say that it's done when it isn't.
    def join_all(user, rules)
      finder = TransferFinder.new(user)
      wanted = rules.select(&:accepted).to_h { |rule| [rule, finder.pairs_of(rule.key).size] }
      finder.join
      left = wanted.sum { |rule, pairs| pairs - rule.movements.count }
      return if left.zero?

      raise Problem, "#{left} of the #{wanted.values.sum} pairs couldn't be joined up. Look again with preview_transfers. If it keeps happening, the owner can answer on Tuppence's Transfers page."
    end

    def keep(rule)
      {from: rule.from_account.name, to: rule.to_account.name, leaving_words: rule.leaving_words, arriving_words: rule.arriving_words,
       accepted: rule.accepted, transfers: rule.movements.count}
    end
  end

  def undoable? = transfer_rules.any?

  # Forgets its answers, and turns their transfers back into money out and money in. Returns how many answers that was, or nil, having changed
  # nothing, if one of the transfers can't be.
  def undo
    user.with_lock do
      reload
      rules = transfer_rules.to_a
      next 0 if rules.empty?

      stuck = rules.find { |rule| !rule.undo }
      if stuck
        errors.add(:base, stuck.errors[:base].first)
        raise ActiveRecord::Rollback
      end
      update!(undone_at: Time.current)
      rules.size
    end
  end
end
