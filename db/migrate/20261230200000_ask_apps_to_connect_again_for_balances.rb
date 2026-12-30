# Apps that were let in before could see payments and names. Now they can see balances and the plan too, so each one has to ask
# the owner again.
class AskAppsToConnectAgainForBalances < ActiveRecord::Migration[8.1]
  def up
    execute "DELETE FROM oauth_access_grants"
    execute "DELETE FROM oauth_access_tokens"
    execute "DELETE FROM connected_apps"
  end

  def down
  end
end
