# What the owner wants to remember about a payment. A transfer that's joined up from two has both of their notes, and each payment's own
# is kept with what its bank said, for when it's split.
class AddNotesToPayments < ActiveRecord::Migration[8.1]
  def change
    add_column :movements, :note, :text
    add_column :bank_transactions, :note_before, :text
  end
end
