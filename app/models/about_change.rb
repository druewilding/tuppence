# What an AI app added to what the owner would like apps to know about them, or took out of it, all in one go. It's kept so that the owner
# can see it, and undo it. `before` and `after` are all of `User#about_owner`, or nil if there was nothing.
class AboutChange < ApplicationRecord
  # The longest line an app can add.
  LONGEST_LINE = 300
  # The most lines in one go, each way.
  MOST = 20

  belongs_to :user
  # Who made it, unless that app has been disconnected since.
  belongs_to :connected_app, optional: true

  scope :newest_first, -> { order(id: :desc) }

  validates :app_name, presence: true

  # Something that can't be done, in words that can be shown.
  class Problem < StandardError; end

  # Takes out some lines and adds others at the end. The rest stays as the owner wrote it, so an app can't lose what it can't see or what
  # has been written since it looked. It does all of them or none. Leaves out lines that are there already, and returns nil if nothing changes.
  def self.make(app, add: [], remove: [])
    # Whatever is there, or an app could find out a hidden number by guessing.
    if [*add, *remove].any? { |line| line.include?(HiddenNumbers::HIDDEN) || HiddenNumbers.any?(line.squish) }
      raise Problem, "Only the owner can add or change a line with a long number in it, as those are hidden from you. If it's a date, write the month as a word, such as 5 May 2026."
    end

    user = app.user
    user.with_lock do
      before = user.about_owner
      lines = before.to_s.lines(chomp: true)
      remove.map(&:squish).uniq.each { |line| lines = without(lines, line) }
      add.map(&:squish).each { |line| lines << line unless line.empty? || lines.any? { |there| there.squish.casecmp?(line) } }

      after = User.normalize_value_for(:about_owner, lines.join("\n"))
      next if after == before
      raise Problem, "There's only room for #{User::MOST_ABOUT} characters, so ask the owner what could be shorter or go." if after && after.length > User::MOST_ABOUT

      user.update!(about_owner: after)
      create!(user:, connected_app: app, app_name: app.name, before:, after:)
    end
  end

  def self.without(lines, line)
    rest = lines.reject { |there| there.squish == line }
    return rest if line.present? && rest.size < lines.size
    raise Problem, "There's no line that says “#{line}”. It may have changed since you last looked."
  end
  private_class_method :without

  def added = after.to_s.lines(chomp: true).reject(&:blank?) - before.to_s.lines(chomp: true)

  def removed = before.to_s.lines(chomp: true).reject(&:blank?) - after.to_s.lines(chomp: true)

  # Only while it's all still as the app left it. Undoing the latest one makes it so for the one before.
  def undoable? = undone_at.nil? && user.about_owner == after

  # Gives whether it could.
  def undo
    user.with_lock do
      reload
      next false unless undoable?

      user.update!(about_owner: before)
      update!(undone_at: Time.current)
    end
  end
end
