# Which forms for adding a payment have been used, so that sending one again doesn't add it twice.
class CreateSentForms < ActiveRecord::Migration[8.1]
  def change
    create_table :sent_forms do |t|
      t.references :user, null: false, foreign_key: true
      t.string :key, null: false
      t.string :digest, null: false
      t.datetime :created_at, null: false
      t.index [:user_id, :key], unique: true
    end
  end
end
