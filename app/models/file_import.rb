# A file of payments from the owner's bank. It waits here until they've seen what's in it and said where it goes, and then
# its payments go into the ledger. After that, it remembers which days it covered and what the bank said was in the account.
class FileImport < ApplicationRecord
  # Adding a file takes less than this, so one that's still going has been interrupted.
  IMPORT_LIMIT = 15.minutes

  CURRENCY = NatwestFile::CURRENCY

  belongs_to :user
  belongs_to :account, optional: true

  # Nobody has said where these go yet.
  scope :waiting, -> { where(account_id: nil) }
  scope :done, -> { where.not(imported_at: nil) }

  # Reads a file, and keeps it instead of any other that was waiting. Raises NatwestFile::Unreadable if it can't.
  def self.start(user:, contents:)
    file = NatwestFile.new(contents)
    transaction do
      user.file_imports.waiting.destroy_all
      user.file_imports.create!(fingerprint: fingerprint(file.account_number), payments: file.payments,
        first_on: file.first_on, last_on: file.last_on, opening_minor_units: file.opening.minor_units, closing_minor_units: file.closing.minor_units,
        gaps: file.gaps.map { |gap| {after: gap.after, before: gap.before, minor_units: gap.money.minor_units} })
    end
  end

  # The one that goes up to the latest day, out of some that are done. Older files can be brought in after it.
  def self.newest(imports) = imports.max_by { |import| [import.last_on, import.imported_at] }

  # Account numbers are short enough to guess, so this needs a key that isn't in the database.
  def self.fingerprint(number)
    OpenSSL::HMAC.hexdigest("SHA256", Rails.application.key_generator.generate_key("account numbers in files", 32), number)
  end

  def imported? = imported_at.present?

  def importing? = importing_since.present? && importing_since > IMPORT_LIMIT.ago

  # Whether it went wrong or was interrupted, so the owner has to try again.
  def stuck? = account_id.present? && !imported? && !importing?

  # Where files for the same account at the bank have gone before.
  def known_account
    @known_account ||= user.accounts.money.find_by(id: user.file_imports.where(fingerprint:).where.not(account_id: nil).order(id: :desc).limit(1).select(:account_id))
  end

  # The owner's accounts that this could be, if it hasn't been here before.
  def possible_accounts = usable_accounts.where.not(id: with_files)

  # Ones that have had files for what looks like another account. It could still be the same one, if SECRET_KEY_BASE has
  # changed since.
  def doubtful_accounts = usable_accounts.where(id: with_files)

  def opening = Money.new(minor_units: opening_minor_units, currency: CURRENCY)

  def closing = Money.new(minor_units: closing_minor_units, currency: CURRENCY)

  # Where the balances in the file don't follow on from each other.
  def gaps_found
    gaps.map { |gap| NatwestFile::Gap.new(after: Date.iso8601(gap["after"]), before: Date.iso8601(gap["before"]), money: Money.new(minor_units: gap["minor_units"], currency: CURRENCY)) }
  end

  # What's waiting, as BankPayments, with the oldest first.
  def bank_payments = @bank_payments ||= payments.map { |details| BankPayment.new(details, CURRENCY) }

  # How many of them aren't in the account already.
  def count_new
    known_account ? FileAdder.new(self, known_account).count_new : bank_payments.size
  end

  # Starts putting its payments in a new account. Gives the account, which has errors if it isn't valid.
  def open_account(name:, kind:)
    new_account = user.accounts.new(name:, kind:, currency: CURRENCY, opened_on: [first_on, Date.current].min, starting_balance: opening.to_plain_s)
    import_later { new_account if !known_account && new_account.save }
    new_account
  end

  # Starts putting its payments in an account that's already here. Returns false if that isn't possible.
  def use_account(id = nil)
    import_later { known_account ? usable_accounts.find_by(id: known_account) : usable_accounts.find_by(id:) }
  end

  # How much more the bank said was in the account when this file ends than Tuppence makes it.
  def difference = closing - account.balance_on(last_on)

  private

  def usable_accounts = user.accounts.money.active.where(currency: CURRENCY).where.missing(:bank_account).order(:name)

  def with_files = user.file_imports.where.not(account_id: nil).select(:account_id)

  # Only one file at a time goes into an account, as each one has to know what's there already.
  def import_later
    token = SecureRandom.hex
    claimed = transaction do
      reload(lock: true)
      @known_account = nil
      next false if imported? || importing?

      chosen = yield
      next false if chosen.nil? || user.file_imports.where(account: chosen).any?(&:importing?)

      update!(account: chosen, importing_since: Time.current, import_token: token, problem: nil)
    end
    FileImportJob.perform_later(id, token) if claimed
    claimed
  end
end
