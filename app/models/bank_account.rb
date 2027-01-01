# An account at the owner's bank, and which of their accounts here its payments go to.
class BankAccount < ApplicationRecord
  KINDS = {"SVGS" => "savings", "CARD" => "credit_card", "LOAN" => "loan"}.freeze

  # A fetch gives up before this, so one that's still going has been interrupted.
  FETCH_LIMIT = 15.minutes

  # In the morning, when banks have finished their night's work and the backup is done.
  HOUR = 5
  # Many banks only allow about four fetches a day when the owner isn't there, so one that failed has to wait.
  TRY_AGAIN_AFTER = 6.hours
  # How long payments can stop arriving before it's worth telling the owner.
  STUCK_AFTER = 2.days
  # How long the owner has to choose where an account's older payments go, if they had to be fetched before that.
  HISTORY_KEPT = 1.week

  belongs_to :bank_connection
  belongs_to :account, optional: true
  delegate :user, :bank_name, to: :bank_connection

  # In use, so the owner is counting on its payments.
  scope :followed, -> { joins(:account).merge(Account.active) }

  # Fetches from every account that hasn't been fetched since the last 5 in the morning.
  def self.fetch_due
    followed.includes(:account, :bank_connection).select { |bank_account| bank_account.due? && BankSource.for(bank_account.bank_connection) }.each(&:fetch_later)
  end

  # Older payments that the owner never said where to put.
  def self.forget_unused_history
    where(account_id: nil, history_fetched_at: ...HISTORY_KEPT.ago).update_all(history: nil, history_fetched_at: nil)
  end

  # What to keep about an account from the bank: enough to recognise it, but not its number.
  def self.describe(details)
    number = details.dig("account_id", "iban") || details.dig("account_id", "other", "identification")
    label = [details["details"], details["product"]].filter_map { |text| text.to_s.gsub(/[\d\s]{5,}/, " ").squish.presence }.first
    {
      uid: details["uid"],
      identification_hash: details.fetch("identification_hash"),
      label: (label || "Account").truncate(60),
      number_ending: number.to_s.gsub(/\W/, "").last(4).presence,
      currency: details["currency"].to_s,
      kind: KINDS.fetch(details["cash_account_type"], "current")
    }
  end

  def full_label = number_ending ? "#{label}, ending #{number_ending}" : label

  # An account with several currencies in one says XXX.
  def supported? = Money::DECIMAL_PLACES.key?(currency)

  # The owner's accounts that this could be.
  def possible_accounts
    user.accounts.money.active.where(currency:).where.missing(:bank_account).order(:name)
  end

  # Makes a new account for its payments. Gives the account, which has errors if it isn't valid.
  def open_account(name:, kind:)
    transaction do
      reload(lock: true)
      next account if account

      new_account = user.accounts.new(name:, kind:, currency:, opened_on: Date.current)
      follow(new_account, sets_start: true) if new_account.save
      new_account
    end
  end

  # Sends its payments to an account the owner already has. Returns false if that isn't possible any more.
  def use_account(id)
    transaction do
      reload(lock: true)
      chosen = possible_accounts.find_by(id:)
      next false if account || chosen.nil?

      follow(chosen, sets_start: false)
      true
    end
  end

  # Payments that have already arrived stay.
  def stop = update!(account: nil, fetching_since: nil, fetch_token: nil)

  def fetching? = fetching_since.present? && fetching_since > FETCH_LIMIT.ago

  def can_fetch? = account && !account.closed? && uid.present? && bank_connection.works?

  # Whether to fetch without being asked. One the owner asked for this morning counts as tonight's. The first fetch is
  # always the owner's: it decides how far back the account goes, and banks give less once an approval isn't new.
  def due?
    last_night = Time.current.change(hour: HOUR)
    last_night -= 1.day if last_night.future?
    return false if !can_fetch? || last_fetched_at.nil? || last_fetched_at >= last_night

    last_try_worked = last_tried_at.nil? || last_tried_at <= last_fetched_at
    last_try_worked || last_tried_at <= TRY_AGAIN_AFTER.ago
  end

  # Whether payments aren't arriving, for some other reason than needing approval. It doesn't matter if there's a
  # problem to show, as whatever went wrong may have stopped that from being written down too.
  def stuck?
    return false if account.nil? || account.closed? || !bank_connection.works?
    return true if uid.blank?

    last_fetched_at ? last_fetched_at < STUCK_AFTER.ago : !fetching?
  end

  # Fetches in the background, as it can take a while. Does nothing if that's already happening. `browser` is what banks
  # want to know about the owner's browser when they've asked for this themselves.
  def fetch_later(browser: {})
    return unless can_fetch?

    token = SecureRandom.hex
    claimed = self.class.where(id:).where("fetching_since IS NULL OR fetching_since <= ?", FETCH_LIMIT.ago)
      .update_all(fetching_since: Time.current, last_tried_at: Time.current, fetch_token: token)
    BankFetchJob.perform_later(id, token, browser) if claimed == 1
  end

  # Whether a first fetch now would leave out older payments that the bank gives to those who have just approved it.
  def history_at_risk? = last_fetched_at.nil? && history.nil? && !bank_connection.full_history?

  # What the bank said was in it, if it did.
  def balance = balance_minor_units && Money.new(minor_units: balance_minor_units, currency:)

  # How much more the bank has than Tuppence, on the day of its balance.
  def difference
    balance - (balance_on ? account.balance_on(balance_on) : account.balance) if balance
  end

  private

  def follow(chosen, sets_start:)
    update!(account: chosen, sets_start:, fetching_since: nil, fetch_token: nil, last_fetched_at: nil, last_added: nil, last_unreadable: nil,
      problem: nil, balance_minor_units: nil, balance_on: nil)
  end
end
