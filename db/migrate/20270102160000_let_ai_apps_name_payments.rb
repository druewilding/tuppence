# What AI apps have called payments for the owner, so that they can see it and undo it.
class LetAiAppsNamePayments < ActiveRecord::Migration[8.1]
  def change
    create_table :name_changes do |t|
      t.references :user, null: false, foreign_key: true
      t.references :connected_app, foreign_key: {on_delete: :nullify}
      t.string :app_name, null: false
      t.json :items, null: false
      t.datetime :undone_at
      t.datetime :created_at, null: false
    end
  end
end
