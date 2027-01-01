# Monzo lets Tuppence in with tokens that change every few hours, and only gives its full history for a few minutes.
class LetMonzoConnect < ActiveRecord::Migration[8.1]
  def change
    # Encrypted, as whoever has them can see the owner's money.
    add_column :bank_connections, :tokens, :text
    # What the bank said about older payments, until the owner chooses where they go.
    add_column :bank_accounts, :history, :json
    add_column :bank_accounts, :history_fetched_at, :datetime
  end
end
