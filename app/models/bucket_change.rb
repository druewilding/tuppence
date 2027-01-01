# What an AI app did to the owner's buckets, all in one go. It's kept so that the owner can see it, and undo it.
#
# Each of its `items` says what happened in `words`, as it was then. One for a bucket that was added or changed also has the bucket's id, and how
# it was `before` and `after`. The money that was put in or taken out is in its entries.
class BucketChange < ApplicationRecord
  # The most things in one go.
  MOST = 50

  belongs_to :user
  # Who made it, unless that app has been disconnected since.
  belongs_to :connected_app, optional: true
  has_many :entries, class_name: "BucketEntry"

  scope :newest_first, -> { order(id: :desc) }

  validates :app_name, presence: true

  # Something that can't be done, in words that can be shown.
  class Problem < StandardError; end

  # Collects what's done inside the block of BucketChange.make.
  class Recorder
    attr_reader :items

    def initialize(change)
      @change = change
      @items = []
    end

    # `monthly` and `start` are amounts by account.
    def add(name:, emoji: nil, monthly: {}, start: {})
      bucket = @change.user.buckets.new(name:, emoji:)
      save(bucket)
      set_monthly(bucket, monthly)
      after = BucketChange.keep(bucket)
      items << {bucket_id: bucket.id, before: nil, after:, words: ["Added #{bucket.name}", monthly_words(monthly)].compact.join(", with ")}
      start.each { |account, money| move(money, account:, to: bucket) }
      bucket
    end

    # `monthly` only has the accounts to change. Nothing stops it.
    def change(bucket, details: {}, monthly: {})
      before = BucketChange.keep(bucket)
      was = bucket.name
      bucket.assign_attributes(details)
      save(bucket)
      set_monthly(bucket, monthly)
      words = []
      words << "Renamed #{was} to #{bucket.name}" if bucket.name != was
      words << "Changed the emoji of #{bucket.name} to #{bucket.shown_emoji}" if bucket.emoji != before["emoji"]
      monthly.each do |account, money|
        words << (money.zero? ? "#{bucket.name} gets nothing more per month from #{account.name}" : "#{bucket.name} now gets #{money} per month from #{account.name}")
      end
      items << {bucket_id: bucket.id, before:, after: BucketChange.keep(bucket), words: words.join(". ")}
    end

    # Without a bucket at one end, it's what's spare in the account.
    def move(money, account:, from: nil, to: nil)
      move = BucketMove.new(bucket: to || from, way: to ? "in" : "out", other_id: (from&.id if to), account_id: account.id, amount: money.to_plain_s, change: @change)
      raise Problem, "#{(to || from).name}: #{move.errors.full_messages.to_sentence}" unless move.save

      words = if from && to
        "Moved #{money} from #{from.name} to #{to.name}, in #{account.name}"
      elsif to
        "Put #{money} in #{to.name}, in #{account.name}"
      else
        "Took #{money} out of #{from.name}, in #{account.name}"
      end
      items << {words:}
    end

    private

    def save(bucket)
      bucket.save || raise(Problem, "#{bucket.name.presence || "A bucket"}: #{bucket.errors.full_messages.to_sentence}")
    end

    def set_monthly(bucket, monthly)
      monthly.each do |account, money|
        next bucket.amounts.where(account:).delete_all if money.zero?

        bucket.amounts.find_or_initialize_by(account:).update!(minor_units: money.minor_units)
      end
      bucket.amounts.reset
    end

    def monthly_words(monthly) = monthly.reject { |_, money| money.zero? }.map { |account, money| "#{money} per month from #{account.name}" }.to_sentence.presence
  end

  class << self
    # Does everything in the block, which is given a Recorder, or nothing if there's a Problem.
    def make(app)
      app.user.with_lock do
        change = create!(user: app.user, connected_app: app, app_name: app.name, items: [])
        recorder = Recorder.new(change)
        yield recorder
        change.update!(items: recorder.items)
        change
      end
    end

    # A bucket's details, as they will be once they've been saved as JSON.
    def keep(bucket) = {name: bucket.name, emoji: bucket.emoji, monthly: bucket.amounts.to_h { |some| [some.account_id.to_s, some.minor_units] }}.as_json
  end

  def words = items.pluck("words").reject(&:blank?)

  # Only all of it can be undone, and only while everything it did is still as it was. Money it put in may have been taken out since.
  def undoable?
    undone_at.nil? && items.any? && details.all? { |item| as_it_left?(item) } && money_still_there?
  end

  def undo
    user.with_lock do
      reload
      next false unless undoable?

      entries.delete_all(:delete_all)
      details.reverse_each { |item| put_back(item) }
      update!(undone_at: Time.current)
      true
    end
  end

  private

  def details = items.select { |item| item["bucket_id"] }

  def bucket(item) = user.buckets.includes(:amounts).find_by(id: item["bucket_id"])

  def changed_fields(item) = item["after"].keys.reject { |field| item["before"][field] == item["after"][field] }

  def as_it_left?(item)
    bucket = bucket(item) || (return false)
    now = self.class.keep(bucket)
    return changed_fields(item).all? { |field| now[field] == item["after"][field] } if item["before"]

    now == item["after"] && bucket.plan_lines.none? && bucket.entries.where.not(bucket_change_id: id).or(bucket.entries.where(bucket_change_id: nil)).none?
  end

  def money_still_there?
    held = BucketEntry.where(bucket: user.buckets).group(:bucket_id, :account_id).sum(:minor_units)
    entries.group(:bucket_id, :account_id).sum(:minor_units).none? { |place, sum| sum.positive? && held.fetch(place, 0) < sum }
  end

  def put_back(item)
    bucket = bucket(item)
    return bucket.destroy! unless item["before"]

    fields = changed_fields(item)
    bucket.update!(item["before"].slice(*(fields - ["monthly"])))
    return unless fields.include?("monthly")

    bucket.amounts.delete_all(:delete_all)
    # An account may have gone since.
    user.accounts.money.where(id: item["before"]["monthly"].keys).find_each { |account| bucket.amounts.create!(account:, minor_units: item["before"]["monthly"][account.id.to_s]) }
  end
end
