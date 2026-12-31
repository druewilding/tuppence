module BucketsHelper
  def bucket_bubble(bucket) = bubble(bucket.shown_emoji, tint: bucket.id)

  # What a bucket gets with each plan, or nil if that's nothing.
  def bucket_monthly_words(bucket)
    amounts = bucket.amounts.sort_by { |some| [some.account.currency, some.account.name] }.map { |some| "#{some.money} per month from #{some.account.name}" }
    amounts.to_sentence if amounts.any?
  end

  # Only the ones that don't have a bucket yet, and its own.
  def bucket_category_choices(bucket)
    taken = Current.user.buckets.where.not(id: bucket.id).where.not(category_id: nil).pluck(:category_id)
    [["None, I'll take it out myself", ""], *Current.user.accounts.categories.where(kind: "spending").where.not(id: taken).order(:name).map { |category| [category_choice(category), category.id] }]
  end
end
