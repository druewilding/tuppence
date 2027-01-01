module BucketsHelper
  # Things to say to an AI app about them.
  ASKS = ["I want to go on holiday in July, and it'll cost about €1,200", "Put €50 per month aside for presents", "I've bought all the presents, so take €120 out of that bucket"].freeze

  def bucket_bubble(bucket) = bubble(bucket.shown_emoji, tint: bucket.id)

  # What a bucket gets with each plan, or nil if that's nothing.
  def bucket_monthly_words(bucket)
    amounts = bucket.amounts.sort_by { |some| [some.account.currency, some.account.name] }.map { |some| "#{some.money} per month from #{some.account.name}" }
    amounts.to_sentence if amounts.any?
  end
end
