# When each account started as the plan was made. A file with older payments can move that back later, without changing what's
# in the account today.
class RememberWhenPlannedAccountsStarted < ActiveRecord::Migration[8.1]
  def change
    add_column :plan_accounts, :account_opened_on, :date
    up_only { execute "UPDATE plan_accounts SET account_opened_on = (SELECT opened_on FROM accounts WHERE accounts.id = plan_accounts.account_id)" }
  end
end
