module BucketsHelper
  # Things to say to an AI app about them.
  ASKS = ["Help me save €1,200 for a holiday in July", "Put €50 per month aside for presents", "The holiday will cost €1,500 now, so change my goal", "I've bought all the presents, so take €120 out of that bucket"].freeze

  # What a bucket could be for, when there aren't any yet. Choosing one fills in the form, and only its key is in the address.
  IDEAS = {
    "holiday" => {name: "Holiday", emoji: "🏖️", words: "A holiday"},
    "presents" => {name: "Presents", emoji: "🎁", words: "Presents, all year round"},
    "bike" => {name: "New bike", emoji: "🚲", words: "Something big, such as a bike"},
    "yearly" => {name: "Yearly bills", emoji: "🗓️", words: "Bills that come once a year"}
  }.freeze

  # The outline of a bucket, which is open at the top.
  BUCKET = "M16 6V80Q16 102 38 102H102Q124 102 124 80V6"
  # The inside of it, in the units of its picture.
  BUCKET_TOP = 6
  BUCKET_BOTTOM = 102
  # An amount needs this much room to be in the coloured part. Otherwise it's just above it.
  ROOM_FOR_WORDS = 21

  BucketShape = Data.define(:level, :words_at, :words_size, :words_inside)

  # Where to draw things in a bucket that's `share` full, from 0 to 1, or that has no goal to fill up to. Longer words are smaller, so that they fit.
  def bucket_shape(share, words)
    level = BUCKET_BOTTOM - (BUCKET_BOTTOM - BUCKET_TOP) * (share || 1)
    inside = share.nil? || BUCKET_BOTTOM - level >= ROOM_FOR_WORDS
    BucketShape.new(level: level.round(1), words_at: (inside ? (level + BUCKET_BOTTOM) / 2 : level - 12).round(1), words_size: [19, 155.0 / [words.to_s.size, 1].max].min.round(1), words_inside: inside)
  end

  # What to write in a bucket, and any amounts in other currencies than that.
  def bucket_contents(totals, progress)
    main = progress&.saved || totals.first
    others = totals.reject { |total| total.currency == main.currency }
    [(main.nil? || (main.zero? && others.empty?)) ? "Empty" : main.to_short_s, others]
  end

  def bucket_bubble(bucket) = bubble(bucket.shown_emoji, tint: bucket.id)

  # What a bucket gets with each plan, or nil if that's nothing.
  def bucket_monthly_words(bucket)
    amounts = bucket.amounts.sort_by { |some| [Current.user.currency_order(some.account.currency), some.account.name] }.map { |some| "#{some.money.to_short_s} per month from #{some.account.name}" }
    amounts.to_sentence if amounts.any?
  end

  # The same for a small card, with one amount for each currency and without the accounts.
  def bucket_monthly_totals(bucket)
    bucket.amounts.map(&:money).group_by(&:currency).sort_by { |currency, _| Current.user.currency_order(currency) }.map { |_, some| "#{some.sum(some.first.with(minor_units: 0)).to_short_s} per month" }
  end
end
