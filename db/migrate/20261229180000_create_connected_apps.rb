# Doorkeeper's tables, with the columns for PKCE, resource indicators and client ID metadata documents, and
# connected_apps to hold each connection together. There's no previous_refresh_token column on purpose: without
# it, a refresh token stops working as soon as it's used.
class CreateConnectedApps < ActiveRecord::Migration[8.1]
  def change
    create_table :oauth_applications do |t|
      t.string :name, null: false
      t.string :uid, null: false, index: {unique: true}
      t.string :secret, null: false
      t.text :redirect_uri, null: false
      t.string :scopes, null: false, default: ""
      t.boolean :confidential, null: false, default: true
      t.datetime :client_id_metadata_materialized_at
      t.timestamps
    end

    create_table :connected_apps do |t|
      t.references :user, null: false, foreign_key: true
      t.references :application, null: false, foreign_key: {to_table: :oauth_applications}
      t.datetime :last_used_at, null: false
      t.timestamps
    end

    create_table :oauth_access_grants do |t|
      t.references :connected_app, null: false, foreign_key: {on_delete: :cascade}
      t.references :resource_owner, null: false, foreign_key: {to_table: :users}
      t.references :application, null: false, foreign_key: {to_table: :oauth_applications}
      t.string :token, null: false, index: {unique: true}
      t.integer :expires_in, null: false
      t.text :redirect_uri, null: false
      t.string :scopes, null: false, default: ""
      t.text :resource, null: false
      t.string :code_challenge, null: false
      t.string :code_challenge_method, null: false
      # The token the code was swapped for, so that using the code again ends the connection.
      t.references :access_token
      t.datetime :created_at, null: false
      t.datetime :revoked_at
    end

    create_table :oauth_access_tokens do |t|
      t.references :connected_app, null: false, foreign_key: {on_delete: :cascade}
      t.references :resource_owner, null: false, foreign_key: {to_table: :users}
      t.references :application, null: false, foreign_key: {to_table: :oauth_applications}
      t.string :token, null: false, index: {unique: true}
      t.string :refresh_token, index: {unique: true}
      t.string :refresh_token_scopes
      t.integer :expires_in, null: false
      t.string :scopes, null: false
      t.text :resource, null: false
      t.datetime :created_at, null: false
      t.datetime :revoked_at
    end
  end
end
