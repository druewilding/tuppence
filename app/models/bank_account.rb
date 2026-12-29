# An account at the owner's bank, and which of their accounts here its payments go to.
class BankAccount < ApplicationRecord
  KINDS = {"SVGS" => "savings", "CARD" => "credit_card", "LOAN" => "loan"}.freeze

  # A fetch gives up before this, so one that's still going has been interrupted.
  FETCH_LIMIT = 15.minutes

  belongs_to :bank_connection
  belongs_to :account, optional: true
  delegate :user, :bank_name, to: :bank_connection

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

  # Fetches in the background, as it can take a while. Does nothing if that's already happening. `browser` is what banks
  # want to know about the owner's browser when they've asked for this themselves.
  def fetch_later(browser: {})
    return unless can_fetch?

    token = SecureRandom.hex
    claimed = self.class.where(id:).where("fetching_since IS NULL OR fetching_since <= ?", FETCH_LIMIT.ago)
      .update_all(fetching_since: Time.current, fetch_token: token)
    BankFetchJob.perform_later(id, token, browser) if claimed == 1
  end

  # What the bank said was in it, if it did.
  def balance = balance_minor_units && Money.new(minor_units: balance_minor_units, currency:)

  # How much more the bank has than Tuppence, on the day of its balance.
  def difference
    return unless balance

    entries = account.entries.joins(:movement)
    # What was in it to begin with was there the day before too.
    entries = entries.merge(Movement.where(date: ..balance_on).or(Movement.where(kind: "opening"))) if balance_on
    balance - Money.new(minor_units: entries.sum(:minor_units), currency:)
  end

  private

  def follow(chosen, sets_start:)
    update!(account: chosen, sets_start:, fetching_since: nil, fetch_token: nil, last_fetched_at: nil, last_added: nil, last_unreadable: nil,
      problem: nil, balance_minor_units: nil, balance_on: nil)
  end
end
