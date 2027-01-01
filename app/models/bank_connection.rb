# The owner's approval for Tuppence to read their accounts at one bank. Banks end it after about 180 days, and then it
# needs approving again, which makes a new connection that takes over the old one's accounts.
class BankConnection < ApplicationRecord
  # Where Enable Banking works, and the UK for Monzo.
  COUNTRIES = {
    "AT" => "Austria", "BE" => "Belgium", "BG" => "Bulgaria", "HR" => "Croatia", "CY" => "Cyprus", "CZ" => "Czechia",
    "DK" => "Denmark", "EE" => "Estonia", "FI" => "Finland", "FR" => "France", "DE" => "Germany", "GR" => "Greece",
    "HU" => "Hungary", "IS" => "Iceland", "IE" => "Ireland", "IT" => "Italy", "LV" => "Latvia", "LI" => "Liechtenstein",
    "LT" => "Lithuania", "LU" => "Luxembourg", "MT" => "Malta", "NL" => "Netherlands", "NO" => "Norway", "PL" => "Poland",
    "PT" => "Portugal", "RO" => "Romania", "SK" => "Slovakia", "SI" => "Slovenia", "ES" => "Spain", "SE" => "Sweden",
    "GB" => "United Kingdom"
  }.freeze

  LONGEST = 180.days
  TIME_TO_APPROVE = 1.hour
  # Many banks give their full history for this long, and about 90 days after that.
  FULL_HISTORY = 1.hour
  # How long before it runs out to ask for another approval.
  NOTICE = 1.week

  belongs_to :user
  has_many :bank_accounts, dependent: :destroy

  scope :approved, -> { where.not(session_id: nil) }
  scope :waiting, -> { where(session_id: nil) }
  # Those that bring in payments for an account the owner uses.
  scope :followed, -> { approved.where(id: BankAccount.followed.select(:bank_connection_id)) }

  # Where the owner approves it, straight after starting.
  attr_accessor :approval_address

  # Gives a connection that's waiting for approval, or nil if there's no such bank.
  def self.start(user:, bank_name:, country:, source: BankSource.in(country))
    bank = source.banks(country).find { |bank| bank["name"] == bank_name }
    return unless bank

    user.bank_connections.waiting.where(created_at: ...TIME_TO_APPROVE.ago).destroy_all
    state = SecureRandom.urlsafe_base64(32)
    # A minute less than the most the bank allows, in case its clock is behind.
    valid_until = [LONGEST, bank["maximum_consent_validity"].to_i.seconds].select(&:positive?).min.from_now - 1.minute
    approval_address = source.start(bank: bank_name, country:, valid_until:, state:)
    user.bank_connections.create!(bank_name:, country:, valid_until:, state_digest: digest(state), approval_address:)
  end

  # The one that this answer from a bank is for. The owner may have come back in another browser, so it's found by what
  # was sent rather than by a cookie.
  def self.waiting_for(state)
    waiting.where(created_at: TIME_TO_APPROVE.ago..).find_by(state_digest: digest(state)) if state.present?
  end

  def self.digest(state) = OpenSSL::Digest::SHA256.hexdigest(state.to_s)

  def monzo? = bank_name == Monzo::NAME && country == Monzo::COUNTRY

  # Uses the code from the bank, and finds out which accounts it's for.
  def approve(code, source: BankSource.for(self))
    answer = source.approve(code)
    take_over(answer.fetch("session_id"), answer.fetch("accounts"))
  end

  # The first half of connecting to Monzo, with the code it gave. Then the owner has to approve it in Monzo's app.
  def sign_in(code, source: BankSource.for(self))
    source.sign_in(code)
    update!(state_digest: nil)
  end

  def signed_in? = session_id.nil? && tokens.present?

  # The second half. Raises MONZO_NOT_APPROVED if the owner hasn't done that yet. Monzo only gives its full history for a few
  # minutes, so this fetches it straight away, even for accounts that the owner hasn't said where to put yet.
  def finish(source: BankSource.for(self))
    return unless take_over("monzo", source.accounts)

    bank_accounts.each(&:fetch_later)
    BankHistoryJob.perform_later(id)
  end

  # The tokens for Monzo, or nil if there aren't any, or SECRET_KEY_BASE has changed since.
  def read_tokens
    JSON.parse(self.class.encryptor.decrypt_and_verify(tokens)) if tokens
  rescue ActiveSupport::MessageEncryptor::InvalidMessage
    nil
  end

  def write_tokens(values) = update!(tokens: self.class.encryptor.encrypt_and_sign(values.to_json))

  # The key isn't in the database, so neither the database nor its backups are enough to get in.
  def self.encryptor
    ActiveSupport::MessageEncryptor.new(Rails.application.key_generator.generate_key("tokens for banks", 32), cipher: "aes-256-gcm", serializer: ActiveSupport::MessageEncryptor::NullSerializer)
  end

  def works? = session_id.present? && ended_at.nil? && valid_until.future?

  # Counted from before the owner went to the bank, to be on the safe side.
  def full_history? = created_at > (monzo? ? Monzo::FULL_HISTORY : FULL_HISTORY).ago

  # Whether the bank may still be giving its full history. It's worth asking, as it counts from when the owner said yes.
  def just_approved? = created_at > TIME_TO_APPROVE.ago

  # Not for a brand new one, as some banks only give a few days.
  def runs_out_soon? = works? && valid_until < NOTICE.from_now && created_at < NOTICE.ago

  def needs_approval? = !works? || runs_out_soon?

  # Forgets the bank. Payments that have already arrived stay.
  def disconnect(source: BankSource.for(self))
    begin
      source&.close(session_id) if works?
    rescue BankSource::Error => error
      # It ends by itself in time, and Tuppence can't use it without the session.
      logger.warn("Couldn't close a bank connection: #{error.code}")
    end
    destroy!
  end

  private

  # Everything that approving replaced is closed in the background, as the owner is waiting. Gives nil if the same
  # approval has already been used, such as when a button is pressed twice.
  def take_over(session_id, accounts)
    replaced = transaction do
      reload(lock: true)
      next if self.session_id

      update!(session_id:, state_digest: nil)
      accounts.each { |details| take(details) }
      # A pot that Monzo didn't mention is gone. Nothing could approve the old connection again. But one that still has a
      # current account is from someone else's Monzo, such as a partner's, so it carries on.
      user.bank_connections.approved.where.not(id:).select { |other| other.monzo? && other.bank_accounts.all?(&:monzo_pot?) }.each(&:destroy!) if monzo?
      # Any that this one has completely taken over.
      user.bank_connections.approved.where.not(id:).where.missing(:bank_accounts).destroy_all
    end
    return unless replaced

    # Monzo ended the old one by itself.
    replaced.reject(&:monzo?).select(&:works?).each { |connection| BankCloseJob.perform_later(connection.session_id) }
  end

  # An account that was here before keeps its place, whichever connection it came through.
  def take(details)
    described = BankAccount.describe(details)
    bank_account = known_account(described) || bank_accounts.new
    # An account's currency never changes, though a bank may not always mention it.
    described.delete(:currency) if bank_account.supported?
    bank_account.update!(bank_connection: self, problem: nil, **described)
  end

  # Accounts in several currencies may share a hash, so the currency has to match too, if both are known.
  def known_account(described)
    same = BankAccount.joins(:bank_connection).where(bank_connections: {user_id:})
      .where.not(bank_connection_id: id).where(identification_hash: described[:identification_hash]).to_a
    same.find { |bank_account| bank_account.currency == described[:currency] } ||
      (same.first if same.one? && !(same.first.supported? && Money::DECIMAL_PLACES.key?(described[:currency])))
  end
end
