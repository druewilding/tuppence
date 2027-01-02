# The owner's plan for their money until the next payday: what they expect to pay from some of their accounts, and what they
# want to put aside. What's left is safe to spend. Planning never changes the ledger.
class Plan < ApplicationRecord
  LONGEST = 100

  belongs_to :user
  has_many :plan_accounts, dependent: :destroy
  has_many :accounts, through: :plan_accounts
  has_many :lines, -> { order(:id) }, class_name: "PlanLine", dependent: :destroy, inverse_of: :plan
  # What AI apps have changed in it.
  has_many :plan_changes, dependent: :delete_all
  # What it has put in buckets. That stays there once the plan is over, even if the plan is deleted.
  has_many :bucket_entries
  before_destroy -> { over? ? bucket_entries.update_all(plan_id: nil, plan_line_id: nil) : BucketEntry.where(plan_id: id).delete_all }, prepend: true

  scope :newest_first, -> { order(starts_on: :desc, id: :desc) }
  scope :current, -> { where(ends_on: Date.current..) }

  validates :starts_on, :ends_on, presence: true
  validates :ends_on, comparison: {greater_than: :starts_on, less_than_or_equal_to: ->(plan) { plan.starts_on + LONGEST }, message: "needs to be in the next few months"}, if: -> { starts_on && ends_on }
  validate :accounts_are_the_owners

  # What to suggest for a new plan: the accounts in the last one, if they're still open, and the next payday. With only one
  # account, there's nothing to choose.
  Start = Data.define(:accounts, :ends_on)

  def self.suggested_start(user)
    accounts = user.accounts.money.active.order(:name).to_a
    before = user.plans.newest_first.first&.account_ids.to_a
    chosen = accounts.select { |account| before.include?(account.id) }
    Start.new(accounts: chosen.presence || (accounts.one? ? accounts : []), ends_on: RegularPayments.next_payday(user))
  end

  # Makes a plan with what Tuppence expects already in it. `made_by` is the name of the AI app, if one is making it. Returns it unsaved, with errors, if something's wrong.
  def self.start(user, account_ids:, ends_on:, made_by: nil)
    plan = user.plans.new(starts_on: Date.current, ends_on:, made_by:, accounts: user.accounts.money.active.where(id: account_ids).order(:name))
    transaction do
      next unless plan.save

      PlanSuggestions.new(plan).fill
      plan.reload
    end
    plan
  end

  def reload(...)
    @progress = @balances = @expected_payments = @ordered_accounts = @latest_payments = @bucket_money = @put_in = nil
    super
  end

  # Saves changes to its lines, which are given by id, and adds a new one if anything was typed for it. Everything's saved, or
  # nothing is. Anything that has gone since the page was loaded is left out. `seen` is the latest change by an AI app that was on
  # the page: lines that one has changed since then stay as they are, as the owner was looking at the old ones.
  def revise(ends_on:, lines: {}, added: {}, seen: nil)
    # All in one, so that nothing can change between reading the lines and saving them.
    transaction do
      self.ends_on = ends_on
      newer = seen ? plan_changes.where(id: (seen + 1)..).flat_map(&:parts).reject(&:undone).map(&:line_id) : []
      @kept, typed = self.lines.select { |line| lines[line.id.to_s] }.partition { |line| newer.include?(line.id) }
      typed.each { |line| line.assign_attributes(lines[line.id.to_s]) }
      @added = self.lines.build(kind: "other", **added) if added.values_at(:name, :amount).any?(&:present?)
      next false unless [self, *self.lines].map(&:valid?).all?

      # A line that the owner has changed is no longer the app's.
      typed.each { |line| line.plan_change = nil if line.changed? }
      [self, *self.lines].each(&:save!)
      @added = @progress = @bucket_money = @put_in = nil
      true
    end
  end

  # The owner's other open accounts, which could be in it too.
  def other_accounts = user.accounts.money.active.where.not(id: plan_accounts.select(:account_id)).order(:name)

  # Adds one of those, with what Tuppence expects there. Everything else in the plan stays as it is. Gives nil if it can't be added.
  def add_account(id)
    with_lock do
      other_accounts.find_by(id:)&.tap do |account|
        # What was planned there starts with the plan, and its balance has everything from before that, whenever it came in.
        plan_accounts.create!(account:, account_opened_on: [account.opened_on, starts_on].max)
        PlanSuggestions.new(reload).fill_in(account)
        reload
      end
    end
  end

  # Whatever the block changes is only there until it ends. It's for showing what a change would do, before the owner makes it.
  def try_out
    transaction(requires_new: true) do
      yield
      raise ActiveRecord::Rollback
    end
    reload
  end

  # A plan always needs one account, so the last one stays.
  def can_remove?(id) = !over? && accounts.many? && accounts.any? { |account| account.id == id.to_i }

  # Takes an account out, with what was planned there. Money that the others send it still leaves them, so those lines stay, and
  # remember where it goes and how much would arrive, in case the account comes back (PlanSuggestions#fill_in). Gives nil if it can't
  # be taken out.
  def remove_account(id)
    with_lock do
      reload
      next unless can_remove?(id)

      account = accounts.find { |some| some.id == id.to_i }
      arriving_in(account).each { |line| line.update!(regular_key: line.key, to_account: nil, arrived: false) }
      # What went in buckets there stays in them.
      bucket_entries.where(account:).update_all(plan_line_id: nil)
      lines.where(account:).destroy_all
      plan_accounts.where(account:).destroy_all
      reload
      account
    end
  end

  # A new line that couldn't be saved, so that it can be put right.
  attr_reader :added

  # Lines that were left alone, as an AI app had changed them since the owner opened the page.
  def kept = @kept || []

  def saved_lines = lines.select(&:persisted?)

  def over? = ends_on_in_database < Date.current

  # Payday, when it's time for the next plan.
  def last_day? = ends_on_in_database == Date.current

  # Counting today and payday itself, as pay can be late.
  def days_left = [(ends_on_in_database - Date.current).to_i + 1, 0].max

  def days = (ends_on_in_database - starts_on).to_i + 1

  # An amount spread evenly until payday. It's rounded down, so that it lasts. In the last week it's all of it.
  def per_week(money) = money.with(minor_units: money.minor_units * 7 / [days_left, 7].max)

  # In the order they're shown.
  def ordered_accounts = @ordered_accounts ||= accounts.sort_by { |account| [user.currency_order(account.currency), account.name] }

  def balance(account) = (@balances ||= Account.balances(ordered_accounts)).fetch(account.id)

  # The day of the latest payment its bank has told Tuppence about, if it has one.
  def latest_payment_on(account) = (@latest_payments ||= BankTransaction.where(account: ordered_accounts).group(:account_id).maximum(:date))[account.id]

  # What nobody has a claim on, which is less than zero if the plan doesn't fit.
  def left(account)
    going = lines_for(account).map { |line| progress.leaving(line).still }
    coming = arriving_in(account).map { |line| progress.arriving(line).still }
    coming.reduce(going.reduce(spare_balance(account), :-), :+)
  end

  # What's in the account and hasn't been spent, as far as Tuppence has been told, without what was in buckets before this plan put
  # any there.
  def spare_balance(account) = balance(account) - expected(account) - in_buckets(account)

  # What the buckets keep back in an account, apart from what this plan puts in them, as that's in its lines.
  def in_buckets(account) = bucket_money.kept(account, without: put_in.select { |(_, account_id), _| account_id == account.id }.to_h { |(bucket_id, _), sum| [bucket_id, sum] })

  # What a line for a bucket has to make up for first, as the bucket has less than nothing in this account.
  def bucket_shortage(line)
    before = bucket_money.in_account(line.bucket, line.account).minor_units - put_in.fetch([line.bucket_id, line.account_id], 0)
    Money.new(minor_units: [-before, 0].max, currency: line.account.currency)
  end

  def bucket_money = @bucket_money ||= BucketMoney.new(user)

  # What the owner has spent, or is about to, that hasn't left these accounts yet. Anything after payday is for the next plan, and
  # one that's over only has real payments.
  def expected_payments = @expected_payments ||= over? ? [] : user.expected_payments.waiting.where(account: ordered_accounts, paid_on: ..ends_on_in_database).includes(:account, :category).oldest_first.to_a

  def expected_from(account) = expected_payments.select { |expected| expected.account_id == account.id }

  def expected(account) = expected_from(account).sum(Money.new(minor_units: 0, currency: account.currency), &:money)

  # How often a line is paid, if it's for a regular payment that Tuppence knows. It's the most often, if there are several with the same words.
  def rhythm_of(line)
    return unless line.regular_key

    @regular_payments ||= RegularPayments.new(user, ordered_accounts, today: starts_on).all
    @regular_payments.select { |regular| regular.account.id == line.account_id && regular.key == line.regular_key }.map(&:rhythm).min_by { |rhythm| rhythm.days.first }
  end

  # What has happened since it was made.
  def progress = @progress ||= PlanProgress.new(self)

  # Lines that move money to this account from another one in the plan.
  def arriving_in(account) = saved_lines.select { |line| line.to_account_id == account.id }

  def lines_for(account) = saved_lines.select { |line| line.account_id == account.id }

  private

  # What its lines have put in, by bucket and account.
  def put_in = @put_in ||= bucket_entries.where.not(plan_line_id: nil).group(:bucket_id, :account_id).sum(:minor_units)

  def accounts_are_the_owners
    errors.add(:base, "Choose at least one account") if accounts.empty?
    errors.add(:base, "Those accounts belong to someone else") if accounts.any? { |account| account.user_id != user_id || !account.money? }
  end
end
