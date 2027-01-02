# What the owner would like AI apps to know about them, and what apps have added to it or taken out, so that the owner can undo it.
class LetTheOwnerTellAiAppsAboutThemselves < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :about_owner, :text

    create_table :about_changes do |t|
      t.references :user, null: false, foreign_key: true
      t.references :connected_app, foreign_key: {on_delete: :nullify}
      t.string :app_name, null: false
      t.text :before
      t.text :after
      t.datetime :undone_at
      t.datetime :created_at, null: false
    end
  end
end
