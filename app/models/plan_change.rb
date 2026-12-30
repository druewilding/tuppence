# What an AI app changed in a plan, all in one go. It's kept so that the owner can see it, and undo it.
class PlanChange < ApplicationRecord
  # The most lines in one go.
  MOST = 50
  # What's kept about a line, which is enough to put it back as it was.
  KEPT = %w[id account_id to_account_id category_id kind name minor_units arriving_minor_units times repeats paid arrived due_on regular_key plan_change_id].freeze

  belongs_to :plan
  # Who made it, unless that app has been disconnected since.
  belongs_to :connected_app, optional: true

  scope :newest_first, -> { order(id: :desc) }

  validates :app_name, presence: true

  # One line in it, as it was `before` and `after`. One of those is nil if it was added or taken out.
  Item = Data.define(:before, :after) do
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

  def parts = items.map { |item| Item.new(before: item["before"], after: item["after"]) }

  # Whether there's anything left to undo. A plan that's over stays as it was.
  def undoable? = undone_at.nil? && !plan.over? && parts.any? { |item| undoing(item) }

  # Puts back whatever is still as the app left it, and says how many lines that was. Anything that has been changed since stays.
  def undo
    plan.with_lock do
      reload
      next 0 unless undoable?

      count = parts.count { |item| undoing(item)&.call }
      update!(undone_at: Time.current)
      count
    end
  end

  private

  # How to undo one line, or nil if that can't be done.
  def undoing(item)
    line = PlanLine.find_by(id: item.line_id, plan_id:)
    case item.kind
    when "added"
      -> { line.destroy! } if line && self.class.keep(line) == item.after
    when "removed"
      back = PlanLine.new(plan:, **item.before)
      # Its id is only free if nothing has put it back already.
      -> { back.save! } if line.nil? && can_go_back?(back)
    else
      line&.assign_attributes(item.before.slice(*item.fields))
      -> { line.save! } if line && item.fields.all? { |field| self.class.keep(PlanLine.find(line.id))[field] == item.after[field] } && line.valid?
    end
  end

  # Not if its category has gone, or the owner has made another line for that.
  def can_go_back?(line)
    return false if line.category_id && (line.category.nil? || (line.kind == "category" && plan.lines.exists?(line.slice(:kind, :account_id, :category_id))))

    line.valid?
  end
end
