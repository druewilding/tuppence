# A bucket's details, with what to put in each month from each account and, for a new one, what's in it to start with.
class BucketForm
  include ActiveModel::Model

  attr_reader :bucket, :accounts

  # `typed` has the amounts as text, by account id: {"1" => {"monthly" => "40", "start" => "100"}}.
  # `goal` is text as well: {"amount" => "400", "currency" => "EUR"}. Leaving the amount blank means there isn't one.
  def initialize(bucket, details: {}, typed: {}, goal: nil)
    @bucket = bucket
    @details = details
    @typed = typed
    @goal = goal
    @accounts = bucket.user.accounts.money.active.starred_first.to_a
    @problems = {}
  end

  def save
    monthly, start = %w[monthly start].map { |field| read(field) }
    start = {} if bucket.persisted?
    check_there_is_enough(start)
    @details = @details.merge(read_goal)
    # Shows everything that's wrong at once.
    unless @problems.empty?
      bucket.tap { |some| some.assign_attributes(@details) }.valid?
      return false
    end

    Bucket.transaction do
      saved = bucket.update(@details)
      raise ActiveRecord::Rollback unless saved

      monthly.each { |account, money| put_monthly(account, money) }
      start.each { |account, money| bucket.entries.create!(account:, minor_units: money.minor_units, name: "To start with", made_on: Date.current) if money.positive? }
      true
    end || false
  end

  # What to show in a box.
  def text(account, field)
    typed = @typed.dig(account.id.to_s, field)
    return typed if typed
    return if bucket.new_record? || field == "start"

    bucket.monthly(account).then { |money| money.to_plain_s unless money.zero? }
  end

  # What a goal can be in. The one it has stays, even if its account has been closed.
  def currencies = [bucket.goal_currency_in_database, *accounts.map(&:currency)].compact.uniq

  # Nil when there's no account to have one in.
  def goal_currency = sent_currency.presence_in(currencies) || currencies.first

  def goal_text = @goal ? @goal["amount"] : bucket.goal&.to_plain_s

  def goal_problem = @problems[:goal] || bucket.errors[:goal].first

  def problem(account, field) = @problems[[account.id, field]]

  def problems? = @problems.any? || bucket.errors.any?

  private

  def sent_currency = @goal && @goal["currency"].presence

  def read_goal
    return {} unless @goal
    return {goal: nil} if @goal["amount"].blank?

    if currencies.empty?
      @problems[:goal] = "needs an open account with money in it"
    elsif sent_currency && currencies.exclude?(sent_currency)
      # Its account may have been closed since the page was opened. The amount was meant in that currency, so it's never read in another.
      @problems[:goal] = "was in a currency that none of your open accounts have. Check the amount and its currency"
    elsif (money = Money.parse(@goal["amount"], goal_currency))
      return {goal: money}
    else
      @problems[:goal] = "doesn't look like an amount. Try something like 1234.50"
    end
    {}
  end

  def read(field)
    accounts.each_with_object({}) do |account, amounts|
      text = @typed.dig(account.id.to_s, field)
      next if text.nil?

      money = Money.parse(text.presence || "0", account.currency)
      if money.nil?
        @problems[[account.id, field]] = "doesn't look like an amount. Try something like 1234.50"
      elsif money.negative?
        @problems[[account.id, field]] = "can't be less than zero"
      elsif money.minor_units > PlanLine::MOST
        @problems[[account.id, field]] = "is too much"
      else
        amounts[account] = money
      end
    end
  end

  # A bucket can only have money that's there.
  def check_there_is_enough(start)
    money = BucketMoney.new(bucket.user)
    start.select { |_, amount| amount.positive? }.each do |account, amount|
      free = money.free(account)
      @problems[[account.id, "start"]] = BucketMove.too_much(account, free) if (free - amount).negative?
    end
  end

  def put_monthly(account, money)
    return bucket.amounts.where(account:).delete_all if money.zero?

    bucket.amounts.find_or_initialize_by(account:).update!(minor_units: money.minor_units)
  end
end
