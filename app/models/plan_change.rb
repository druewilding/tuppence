# What an AI app changed in a plan, all in one go. It's kept so that the owner can see it, and undo it.
class PlanChange < ApplicationRecord
  # The most lines in one go.
  MOST = 50
  # What's kept about a line, which is enough to put it back as it was.
  KEPT = %w[id account_id to_account_id category_id bucket_id kind name minor_units arriving_minor_units times repeats paid arrived due_on regular_key plan_change_id created_at].freeze

  belongs_to :plan
  # Who made it, unless that app has been disconnected since.
  belongs_to :connected_app, optional: true

  scope :newest_first, -> { order(id: :desc) }

  validates :app_name, presence: true

  # One line in it, as it was `before` and `after`. One of those is nil if it was added or taken out. `undone` is whether the owner has
  # undone this part.
  Item = Data.define(:before, :after, :undone) do
    def kind
      return "added" unless before

      after ? "changed" : "removed"
    end

    def line_id = (before || after).fetch("id")

    # What's different, for one that was changed.
    def fields = after.keys.reject { |field| before[field] == after[field] }
  end

  class << self
    # Changes a plan's lines. `added` and `changed` are lines that haven't been saved yet, and `removed` are ones to take out. Returns nil,
    # and changes nothing, unless they're all valid. Each line says what's wrong with it.
    def make(plan, app:, added: [], changed: [], removed: [])
      transaction(requires_new: true) do
        change = create!(plan:, connected_app: app, app_name: app.name, items: [])
        before = PlanLine.where(id: [*changed, *removed]).index_by(&:id).transform_values { |line| keep(line) }
        added.each { |line| line.plan_change = change }
        # Tries them all, to find every problem at once.
        raise ActiveRecord::Rollback unless [*added, *changed].map(&:save).all?

        removed.each(&:destroy!)
        change.update!(items: [
          *added.map { |line| {before: nil, after: keep(line)} },
          *changed.map { |line| {before: before.fetch(line.id), after: keep(line)} },
          *removed.map { |line| {before: before.fetch(line.id), after: nil} }
        ])
        change
      end
    end

    # As it will be once it has been saved as JSON, so that the two can be compared.
    def keep(line) = line.slice(*KEPT).as_json
  end

  def parts = items.map { |item| Item.new(before: item["before"], after: item["after"], undone: !!item["undone"]) }

  # Whether there's anything left to undo. A plan that's over stays as it was.
  def undoable? = !plan.over? && parts.any? { |item| undoing(item) }

  # Puts back whatever is still as the app left it, and says how many lines that was. Anything that has been changed since stays. If that was
  # by a later change, it can be undone once that one has been. `undone_at` is when the last part was.
  def undo
    plan.with_lock do
      reload
      next 0 unless undoable?

      # One at a time, as what was added has to go before what it replaced can come back.
      now = parts.map { |item| !!undoing(item)&.call }
      self.items = items.zip(now).map { |item, undone| undone ? item.merge("undone" => true) : item }
      self.undone_at = Time.current if parts.all?(&:undone)
      save!
      now.count(true)
    end
  end

  private

  # How to undo one line, or nil if that can't be done.
  def undoing(item)
    return if item.undone

    line = PlanLine.find_by(id: item.line_id, plan_id:)
    case item.kind
    when "added"
      -> { line.destroy! } if line && comparable(self.class.keep(line)) == comparable(item.after)
    when "removed"
      back = put_together(item.before)
      # Its id is only free if nothing has put it back already.
      -> { back.save! } if line.nil? && can_go_back?(back)
    else
      line&.assign_attributes(item.before.slice(*item.fields))
      -> { line.save! } if line && item.fields.all? { |field| self.class.keep(PlanLine.find(line.id))[field] == item.after[field] } && line.valid?
    end
  end

  # What was kept about a line, whether or not the account it sends money to is in the plan now. If the owner had ticked it off as
  # arrived, it wouldn't be the app's any more.
  def comparable(kept)
    to = kept["to_account_id"]
    # What was kept before there were buckets doesn't mention them.
    {"bucket_id" => nil}.merge(kept.except("to_account_id", "arrived")).merge("regular_key" => to ? "to:#{to}" : kept["regular_key"])
  end

  # A line as it was, but if its money goes to an account that has joined the plan since, it arrives there (PlanSuggestions#fill_in).
  # If that account has been taken out since, it only leaves (Plan#remove_account).
  def put_together(before)
    line = PlanLine.new(plan:, **before)
    joined = plan.accounts.find { |account| line.regular_key == "to:#{account.id}" } unless line.to_account_id
    line.assign_attributes(to_account: joined, arrived: line.paid) if joined
    line.assign_attributes(regular_key: line.key, to_account: nil, arrived: false) if line.to_account_id && plan.accounts.map(&:id).exclude?(line.to_account_id)
    line
  end

  # Not if its category has gone, or there's another line for the same thing by now.
  def can_go_back?(line)
    return false if (line.category_id && line.category.nil?) || (line.bucket_id && line.bucket.nil?)

    others = PlanLine.where(plan_id:, account_id: line.account_id)
    # An account only has one of each of these, and one for each category.
    return false if (line.way == "pot" || line.kind == "savings") && others.exists?(line.slice(:kind, :category_id, :bucket_id))
    # There can be several regular payments to the same place, so only a line that's newer than this change replaces it.
    return false if line.key && others.where(created_at: created_at..).any? { |other| other.key == line.key }

    line.valid?
  end
end
