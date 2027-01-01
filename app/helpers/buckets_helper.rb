module BucketsHelper
  def bucket_bubble(bucket) = bubble(bucket.shown_emoji, tint: bucket.id)

  # What a bucket gets with each plan, or nil if that's nothing.
  def bucket_monthly_words(bucket)
    amounts = bucket.amounts.sort_by { |some| [some.account.currency, some.account.name] }.map { |some| "#{some.money} per month from #{some.account.name}" }
    amounts.to_sentence if amounts.any?
  end
end
