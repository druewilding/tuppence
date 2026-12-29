# Whether the owner had kept each end of a joined transfer from their rules, so that splitting it can put that back.
class RememberWhatWasKeptFromRules < ActiveRecord::Migration[8.1]
  def change
    add_column :bank_transactions, :kept_from_rules_before, :boolean, null: false, default: false
  end
end
