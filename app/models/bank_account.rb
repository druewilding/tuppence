# An account at the owner's bank, and which of their accounts here its payments go to.
class BankAccount < ApplicationRecord
  KINDS = {"SVGS" => "savings", "CARD" => "credit_card", "LOAN" => "loan"}.freeze

  # A fetch gives up before this, so one that's still going has been interrupted. Those waiting for their turn get longer
  # each time another one starts.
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
    at = Time.current
    followed.includes(:account, :bank_connection).select { |bank_account| bank_account.due? && BankSource.for(bank_account.bank_connection) }
      .each { |bank_account| bank_account.fetch_later(at:) }
  end

  # This fetch's turn has come. They go one at a time, so the others that are waiting are fine too.
  def self.fetch_started(token)
    where(fetch_token: token).or(where(fetching_since: FETCH_LIMIT.ago..)).update_all(fetching_since: Time.current)
  end

  # Older payments that the owner never said where to put.
  def self.forget_unused_history
    where(account_id: nil, history_fetched_at: ...HISTORY_KEPT.ago).update_all(history: nil, history_fetched_at: nil, missing_from: nil, missing_until: nil)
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
  # want to know about the owner's browser when they've asked for this themselves. Accounts that are fetched together have
  # the same `at`.
  def fetch_later(browser: {}, at: Time.current)
    return unless can_fetch?

    token = SecureRandom.hex
    claimed = self.class.where(id:).where("fetching_since IS NULL OR fetching_since <= ?", FETCH_LIMIT.ago)
      .update_all(fetching_since: at, last_tried_at: at, fetch_token: token)
    BankFetchJob.perform_later(id, token, browser) if claimed == 1
  end

  # Whether a first fetch now would leave out older payments that the bank gives to those who have just approved it.
  # One that the owner has stopped starts again when they bring it back in.
  def history_at_risk? = (account_id.nil? || last_fetched_at.nil?) && !whole_history? && !bank_connection.full_history?

  # Whether everything from before the first fetch is waiting here already.
  def whole_history? = !history.nil? && missing_from.nil?

  # Keeps older payments for the first fetch. They add to any from an earlier approval, which may go back further.
  # `reached` is the day they start, if the bank wouldn't go back any further.
  def keep_history(payments, reached:, at:)
    transaction do
      reload(lock: true)
      # The first fetch got there before this.
      next if account_id && last_fetched_at

      missing = if history
        still_missing(known_until: history_fetched_at.to_date, reached:)
      else
        {missing_from: (Monzo::BEGINNING if reached), missing_until: reached}
      end
      update!(history: with_history(payments), history_fetched_at: at, **missing)
    end
  end

  # These payments and the older ones that were kept. Only Monzo has those, and its references never change, so what it
  # says now replaces what it said then.
  def with_history(payments)
    known = payments.to_set { |details| details["entry_reference"] }
    payments + history.to_a.reject { |details| known.include?(details["entry_reference"]) }
  end

  # Which days are missing once there's everything since `reached`, or everything there is if that's nil. Before this,
  # there was everything until `known_until`, apart from any days that were already missing.
  def still_missing(known_until:, reached:)
    if reached && known_until < reached
      {missing_from: missing_from || known_until, missing_until: reached}
    elsif reached && missing_from && missing_from < reached
      {missing_from:, missing_until: [missing_until, reached].min}
    else
      {missing_from: nil, missing_until: nil}
    end
  end

  # Whether payments from before the last fetch never arrived, and approving the bank again could bring them in.
  def missing_payments? = last_fetched_at.present? && missing_from.present?

  # Monzo's pots are known by their account's id and their own.
  def monzo_pot? = uid.to_s.include?(":")

  # What the bank said was in it, if it did.
  def balance = balance_minor_units && Money.new(minor_units: balance_minor_units, currency:)

  # How much more the bank has than Tuppence, on the day of its balance.
  def difference
    balance - (balance_on ? account.balance_on(balance_on) : account.balance) if balance
  end

  private

  def follow(chosen, sets_start:)
    update!(account: chosen, sets_start:, fetching_since: nil, fetch_token: nil, last_fetched_at: nil, last_added: nil, last_unreadable: nil,
      problem: nil, balance_minor_units: nil, balance_on: nil, missing_from: (missing_from if history), missing_until: (missing_until if history))
  end
end
