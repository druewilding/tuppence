# What the bank said about one payment, exactly as it arrived, and the movement it became. There's no movement if the
# owner deleted it, or if it's from before the account starts here.
class BankTransaction < ApplicationRecord
  belongs_to :account
  belongs_to :movement, optional: true

  def payment = @payment ||= BankPayment.new(details, account.currency)
end
