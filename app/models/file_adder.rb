# Adds the payments in a file to the account that the owner chose for it. It's safe to run again if it was interrupted.
class FileAdder
  include AddsPayments

  # The file was given to another run, or it's gone, so this one mustn't write anything more.
  class Replaced < StandardError; end

  SOURCE = "natwest-file"

  def initialize(file_import, account)
    @file_import = file_import
    @account = account
  end

  # How many of its payments aren't in the account already.
  def count_new = new_ones(@file_import.bank_payments).size

  def call
    fresh = new_ones(@file_import.bank_payments)
    write { set_start }
    added = add(fresh)
    write { correct_start }
    write { @file_import.update!(added:, payments: [], imported_at: Time.current, importing_since: nil, import_token: nil) }
    join_transfers
    # After the transfers, as only payments without a category can be joined.
    sort_into_categories
    tick_off_expected_payments
  end

  private

  # A file can stop or start in the middle of a day, so a day may not be all there. But each payment has the balance after
  # it, which tells it from any other for the same amount.
  def new_ones(payments)
    from_files, from_elsewhere = @account.bank_transactions.where(date: @file_import.first_on..@file_import.last_on).order(:id)
      .partition { |row| row.source == SOURCE }
    left = pair(payments, from_files) { |payment| [payment.date, payment.money, payment.details.dig("natwest", "balance")] }
    pair(left, from_elsewhere) { |payment| payment.text.presence && [payment.text, payment.date, payment.money] }
  end

  # An account starts with what the bank said was in it before its earliest file. If payments are missing after that, its
  # balance is out by as much until they arrive, which the account's page explains.
  def set_start
    start_with(@file_import.opening) if @file_import.first_on < @account.opened_on
  end

  # Two files can start on the same day, at different times. Together, they say how the day really started.
  def correct_start
    first_on = @file_import.first_on
    return unless first_on == @account.opened_on && @account.file_imports.done.exists?(first_on:)

    starts = MissingPayments.new(@account).starts_of(first_on)
    start_with(starts.sole) if starts.one?
  end

  def start_with(money)
    return if @account.change(opened_on: @file_import.first_on, starting_balance: money.to_plain_s)

    raise Failed, @account.errors.full_messages.to_sentence.presence || "The account is closed."
  end

  def write
    FileImport.transaction do
      raise Replaced unless FileImport.lock.exists?(id: @file_import.id, account_id: @account.id, import_token: @file_import.import_token)

      yield
    end
  end

  def source_name = SOURCE
end
