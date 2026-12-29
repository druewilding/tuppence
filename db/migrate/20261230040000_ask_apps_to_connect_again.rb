# Apps that were let in before could only read made-up money. Now it's real, so each one has to ask the owner again.
class AskAppsToConnectAgain < ActiveRecord::Migration[8.1]
  def up
    execute "DELETE FROM oauth_access_grants"
    execute "DELETE FROM oauth_access_tokens"
    execute "DELETE FROM connected_apps"
  end

  def down
  end
end
