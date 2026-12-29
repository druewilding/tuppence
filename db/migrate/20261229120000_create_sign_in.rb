class CreateSignIn < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :passkey_handle, null: false, index: {unique: true}
      t.timestamps
    end

    create_table :passkeys do |t|
      t.references :user, null: false, foreign_key: true
      t.string :name, null: false
      t.string :credential_id, null: false, index: {unique: true}
      t.string :public_key, null: false
      t.integer :sign_count, null: false, default: 0
      t.datetime :last_used_at
      t.timestamps
    end

    create_table :passkey_challenges do |t|
      t.string :digest, null: false, index: {unique: true}
      t.datetime :created_at, null: false, index: true
    end

    create_table :sessions do |t|
      t.references :user, null: false, foreign_key: true
      t.references :passkey, foreign_key: {on_delete: :nullify}
      t.string :token_digest, null: false, index: {unique: true}
      t.string :device, null: false
      t.datetime :last_used_at, null: false
      t.timestamps
    end

    create_table :one_time_codes do |t|
      t.string :purpose, null: false
      t.string :digest, null: false, index: {unique: true}
      t.datetime :expires_at
      t.datetime :created_at, null: false
    end
  end
end
