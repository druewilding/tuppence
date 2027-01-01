module BucketsHelper
  # Things to say to an AI app about them.
  ASKS = ["I want to go on holiday in July, and it'll cost about €1,200", "Put €50 per month aside for presents", "The holiday will cost €1,500 now, so change my goal", "I've bought all the presents, so take €120 out of that bucket"].freeze

  # What a bucket could be for, when there aren't any yet. Choosing one fills in the form, and only its key is in the address.
  IDEAS = {
    "holiday" => {name: "Holiday", emoji: "🏖️", words: "A holiday"},
    "presents" => {name: "Presents", emoji: "🎁", words: "Presents, all year round"},
    "bike" => {name: "New bike", emoji: "🚲", words: "Something big, such as a bike"},
    "yearly" => {name: "Yearly bills", emoji: "🗓️", words: "Bills that come once a year"}
  }.freeze

  # The inside of a bucket, from the rim to the bottom, in the units of its picture.
  BUCKET_TOP = 34
  BUCKET_BOTTOM = 104
  # A little always shows when there's something in it.
  LEAST_SHARE = 0.06

  # Coins side by side in rows, each in the gaps of the one above, as one path. The first row touches `top`.
  def self.coins(rows, radius, top: 0)
    rows.each_with_index.flat_map do |(from, count), row|
      count.times.map { |index| "M#{from + index * 17 - radius} #{top + 8 + row * 14}a#{radius} #{radius} 0 1 0 #{radius * 2} 0a#{radius} #{radius} 0 1 0 #{-radius * 2} 0z" }
    end.join
  end

  # Enough to fill the whole bucket, and a few that stick out of the top. Each coin has a smaller circle in it.
  COINS, COIN_MIDDLES = [8, 4.5].map { |radius| coins([[9, 7], [17.5, 6], [9, 7], [17.5, 6], [9, 7], [17.5, 6]], radius) }
  HEAP, HEAP_MIDDLES = [8, 4.5].map { |radius| coins([[43, 3], [34.5, 4]], radius, top: 10) }

  # How far down the coins start.
  def bucket_level(share) = (BUCKET_BOTTOM - (BUCKET_BOTTOM - BUCKET_TOP) * (share.positive? ? [share, LEAST_SHARE].max : 0)).round(1)

  def bucket_bubble(bucket) = bubble(bucket.shown_emoji, tint: bucket.id)

  # What a bucket gets with each plan, or nil if that's nothing.
  def bucket_monthly_words(bucket)
    amounts = bucket.amounts.sort_by { |some| [some.account.currency, some.account.name] }.map { |some| "#{some.money} per month from #{some.account.name}" }
    amounts.to_sentence if amounts.any?
  end

  # The same for a small card, with one amount for each currency and without the accounts.
  def bucket_monthly_totals(bucket)
    bucket.amounts.map(&:money).group_by(&:currency).sort.map { |_, some| "#{some.sum(some.first.with(minor_units: 0))} per month" }
  end
end
