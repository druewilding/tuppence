# When an account that's filled from files needs another one, and which day to download from.
class NextFile
  REMIND_AFTER = 7.days
  # Banks can add payments to the last few days, and a file always has something in it if it starts before the last payment.
  OVERLAP = 3.days

  # What an account needs a file for, for each one the owner has given a file and hasn't connected to its bank since.
  def self.all(user)
    imports = user.file_imports.done.select(:id, :account_id, :last_on, :imported_at).group_by(&:account_id)
    user.accounts.money.active.where(id: imports.keys).where.missing(:bank_account).order(:name)
      .map { |account| new(account, imports.fetch(account.id)) }
  end

  attr_reader :account

  def initialize(account, imports)
    @account = account
    @latest = imports.max_by { |import| [import.last_on, import.imported_at] }
  end

  # The first day it should have.
  def from = @latest.last_on - OVERLAP

  # Goes by when the owner last brought in a file, as a quiet account can be up to date without any new payments.
  def due? = @latest.imported_at.to_date <= Date.current - REMIND_AFTER && account.file_imports.none?(&:importing?)
end
