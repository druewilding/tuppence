class AddEmojiToAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :accounts, :emoji, :string
  end
end
