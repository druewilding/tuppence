# What AI apps have done to the owner's buckets, so that the owner can see it and undo it.
class CreateBucketChanges < ActiveRecord::Migration[8.1]
  def change
    create_table :bucket_changes do |t|
      t.references :user, null: false, foreign_key: true
      t.references :connected_app, foreign_key: {on_delete: :nullify}
      t.string :app_name, null: false
      t.json :items, null: false
      t.datetime :undone_at
      t.datetime :created_at, null: false
    end

    add_reference :bucket_entries, :bucket_change, foreign_key: {on_delete: :nullify}
  end
end
