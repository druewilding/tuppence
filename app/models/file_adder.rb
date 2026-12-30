# Adds the payments in a file to an account. FileImport decides which account, and makes it all or nothing.
class FileAdder
  include AddsPayments

  SOURCE = "natwest-file"

  def initialize(file_import, account)
    @file_import = file_import
    @account = account
  end

  # How many of its payments aren't in the account already.
  def count_new = new_ones(payments).size

  # Gives how many it added.
  def call
    fresh = new_ones(payments)
    set_start(fresh)
    add(fresh)
  end

  # What can be worked out now that they're here.
  def sort
    join_transfers
    # After the transfers, as only payments without a category can be joined.
    sort_into_categories
  end

  private

  def payments = @file_import.bank_payments

  # An account that's new starts with whatever makes it end up at the file's balance. One that's here already starts earlier
  # if the file does, and what's in it now stays the same.
  def set_start(fresh)
    first_on = @file_import.first_on
    if @account.previously_new_record?
      start = payments.map(&:money).reduce(@file_import.closing, :-)
    elsif first_on < @account.opened_on
      # Including any that its bank had for days before it started.
      earlier = fresh.select { |payment| payment.date < @account.opened_on }.map(&:money)
      earlier += @account.bank_transactions.where(too_early: true, date: first_on..).map { |row| row.payment.money }
      start = earlier.reduce(Money.parse(@account.starting_balance, @account.currency), :-)
    else
      return
    end
    raise Failed, @account.errors.full_messages.to_sentence unless @account.change(opened_on: first_on, starting_balance: start.to_plain_s)
  end

  def write = yield

  def source_name = SOURCE
end
