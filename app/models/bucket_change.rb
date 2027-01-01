# What an AI app did to the owner's buckets, all in one go. It's kept so that the owner can see it, and undo it.
#
# Each of its `items` says what happened in `words`, as it was then. One for a bucket that was added or changed also has the bucket's id, and how
# it was `before` and `after`. The money that was put in or taken out is in its `entries`, and one for that says how many it made, and what was
# free in the account first.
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
    def add(name:, emoji: nil, goal: nil, monthly: {}, start: {})
      bucket = @change.user.buckets.new(name:, emoji:, goal:)
      save(bucket)
      set_monthly(bucket, monthly)
      after = BucketChange.keep(bucket)
      items << {bucket_id: bucket.id, before: nil, after:, words: ["Added #{bucket.name}", [("a goal of #{goal}" if goal), monthly_words(monthly)].compact.to_sentence.presence].compact.join(", with ")}
      start.each { |account, money| move(money, account:, to: bucket) }
      bucket
    end

    # `monthly` only has the accounts to change. Nothing stops it.
    def change(bucket, details: {}, monthly: {})
      before = BucketChange.keep(bucket)
      was, was_goal = bucket.name, bucket.goal
      bucket.assign_attributes(details)
      save(bucket)
      set_monthly(bucket, monthly)
      words = []
      words << "Renamed #{was} to #{bucket.name}" if bucket.name != was
      words << "Changed the emoji of #{bucket.name} to #{bucket.shown_emoji}" if bucket.emoji != before["emoji"]
      words << (bucket.goal ? "#{bucket.name} now has a goal of #{bucket.goal}" : "#{bucket.name} no longer has a goal") if bucket.goal != was_goal
      monthly.each do |account, money|
        words << (money.zero? ? "#{bucket.name} gets nothing more per month from #{account.name}" : "#{bucket.name} now gets #{money} per month from #{account.name}")
      end
      items << {bucket_id: bucket.id, before:, after: BucketChange.keep(bucket), words: words.join(". ")}
    end

    # Without a bucket at one end, it's what's spare in the account.
    def move(money, account:, from: nil, to: nil)
      free = BucketMoney.new(@change.user).free(account)
      move = BucketMove.new(bucket: to || from, way: to ? "in" : "out", other_id: (from&.id if to), account_id: account.id, amount: money.to_plain_s, change: @change)
      raise Problem, "#{(to || from).name}: #{move.errors.full_messages.to_sentence}" unless move.save

      words = if from && to
        "Moved #{money} from #{from.name} to #{to.name}, in #{account.name}"
      elsif to
        "Put #{money} in #{to.name}, in #{account.name}"
      else
        "Took #{money} out of #{from.name}, in #{account.name}"
      end
      items << {words:, entries: [from, to].compact.size, account_id: account.id, free: free.minor_units}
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
    def keep(bucket) = {name: bucket.name, emoji: bucket.emoji, goal: bucket.goal&.to_h, monthly: bucket.amounts.to_h { |some| [some.account_id.to_s, some.minor_units] }}.as_json
  end

  def words = items.pluck("words").reject(&:blank?)

  # Only all of it can be undone, and only while everything it did is still as it was. Money it put in may have been taken out since.
  def undoable?
    undone_at.nil? && items.any? && details.all? { |item| as_it_left?(item) } && names_free? && money_still_there? && room_for_it?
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
  rescue ActiveRecord::RecordInvalid
    # Something that isn't checked for here is in the way, so it all stays as it is.
    false
  end

  private

  def details = items.select { |item| item["bucket_id"] }

  def bucket(item) = user.buckets.includes(:amounts).find_by(id: item["bucket_id"])

  def changed_fields(item) = item["after"].keys.reject { |field| item["before"][field] == item["after"][field] }

  def as_it_left?(item)
    bucket = bucket(item) || (return false)
    now = self.class.keep(bucket)
    return changed_fields(item).all? { |field| now[field] == item["after"][field] } if item["before"]

    # One from before there were goals doesn't mention them.
    now == {"goal" => nil, **item["after"]} && bucket.plan_lines.none? && bucket.entries.where.not(bucket_change_id: id).or(bucket.entries.where(bucket_change_id: nil)).none?
  end

  # Whether nothing else has taken a name that a bucket would get back.
  def names_free?
    names = user.buckets.pluck(:id, :name).to_h
    details.reverse_each do |item|
      next names.delete(item["bucket_id"]) unless item["before"]

      names[item["bucket_id"]] = item["before"]["name"] if changed_fields(item).include?("name")
    end
    names.values.uniq { |name| name.downcase(:ascii) }.size == names.size
  end

  # A bucket or an account that has gone since took its entries with it.
  def money_still_there?
    return false if entries.count < items.sum { |item| item["entries"].to_i }

    held = BucketEntry.where(bucket: user.buckets).group(:bucket_id, :account_id).sum(:minor_units)
    entries.group(:bucket_id, :account_id).sum(:minor_units).none? { |place, sum| sum.positive? && held.fetch(place, 0) < sum }
  end

  # What it took out goes back in, so that has to be free, as another bucket may have it by now or the owner may have spent it. If there was too
  # little before the change as well, it only has to be no worse than it was.
  def room_for_it?
    taken = entries.group(:account_id).sum(:minor_units).select { |_, sum| sum.negative? }
    return true if taken.empty?

    money = BucketMoney.new(user)
    user.accounts.where(id: taken.keys).all? do |account|
      before = items.find { |item| item["account_id"] == account.id }&.fetch("free") || 0
      money.free(account).minor_units + taken.fetch(account.id) >= [before, 0].min
    end
  end

  def put_back(item)
    bucket = bucket(item)
    return bucket.destroy! unless item["before"]

    fields = changed_fields(item)
    details = item["before"].slice(*(fields - ["monthly"]))
    details["goal"] &&= Money.new(**details["goal"].symbolize_keys)
    bucket.assign_attributes(details)
    bucket.save!(context: :undo)
    return unless fields.include?("monthly")

    bucket.amounts.delete_all(:delete_all)
    # An account may have gone since.
    user.accounts.money.where(id: item["before"]["monthly"].keys).find_each { |account| bucket.amounts.create!(account:, minor_units: item["before"]["monthly"][account.id.to_s]) }
  end
end
