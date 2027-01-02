# What the owner wants to remember about a payment that hasn't arrived yet. It's copied to the payment that ticks it off, and that
# payment's own note is kept here, for if it wasn't the right one.
class AddNotesToExpectedPayments < ActiveRecord::Migration[8.1]
  def change
    add_column :expected_payments, :note, :text
    add_column :expected_payments, :payment_note_before, :text
  end
end
