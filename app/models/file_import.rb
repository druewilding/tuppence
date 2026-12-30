# A file of payments from the owner's bank. It waits here until they've seen what's in it and said where it goes, and then
# its payments go into the ledger. After that, it remembers which days it covered and what the bank said was in the account.
class FileImport < ApplicationRecord
  CURRENCY = NatwestFile::CURRENCY

  belongs_to :user
  belongs_to :account, optional: true

  scope :waiting, -> { where(imported_at: nil) }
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

  # Account numbers are short enough to guess, so this needs a key that isn't in the database.
  def self.fingerprint(number)
    OpenSSL::HMAC.hexdigest("SHA256", Rails.application.key_generator.generate_key("account numbers in files", 32), number)
  end

  def imported? = imported_at.present?

  # Where files for the same account at the bank have gone before.
  def known_account
    @known_account ||= user.accounts.money.find_by(id: user.file_imports.done.where(fingerprint:).select(:account_id))
  end

  # The owner's accounts that this could be, if it hasn't been here before.
  def possible_accounts
    user.accounts.money.active.where(currency: CURRENCY).where.missing(:bank_account)
      .where.not(id: user.file_imports.done.select(:account_id)).order(:name)
  end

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

  # Puts its payments in a new account. Gives the account, which has errors if it isn't valid.
  def open_account(name:, kind:)
    # Its real start is worked out from the file.
    new_account = user.accounts.new(name:, kind:, currency: CURRENCY, opened_on: [first_on, Date.current].min)
    import { new_account if !known_account && new_account.save }
    new_account
  end

  # Puts its payments in an account that's already here. Returns false if that isn't possible any more.
  def use_account(id)
    import { (known_account || possible_accounts.find_by(id:)).then { |chosen| chosen if chosen && !chosen.closed? && chosen.bank_account.nil? } }
  end

  # How much more the bank said was in the account when this file starts than Tuppence makes it. If it isn't zero, payments
  # are probably missing between this file and the one before.
  def difference_before = opening - account.balance_on(first_on - 1)

  # The same, for when it ends.
  def difference_after = closing - account.balance_on(last_on)

  private

  # All or nothing, so a file that's sent twice, or that goes wrong halfway, can't leave a mess.
  def import
    adder = transaction do
      reload(lock: true)
      @known_account = nil
      next if imported?

      chosen = yield
      next unless chosen

      FileAdder.new(self, chosen).tap { |adder| update!(account: chosen, added: adder.call, payments: [], imported_at: Time.current) }
    end
    adder&.sort
    adder.present?
  end
end
