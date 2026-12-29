# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_29_120000) do
  create_table "one_time_codes", force: :cascade do |t|
    t.string "purpose", null: false
    t.string "digest", null: false
    t.datetime "expires_at"
    t.datetime "created_at", null: false
    t.index ["digest"], name: "index_one_time_codes_on_digest", unique: true
  end

  create_table "passkey_challenges", force: :cascade do |t|
    t.string "digest", null: false
    t.datetime "created_at", null: false
    t.index ["created_at"], name: "index_passkey_challenges_on_created_at"
    t.index ["digest"], name: "index_passkey_challenges_on_digest", unique: true
  end

  create_table "passkeys", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "name", null: false
    t.string "credential_id", null: false
    t.string "public_key", null: false
    t.integer "sign_count", default: 0, null: false
    t.datetime "last_used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["credential_id"], name: "index_passkeys_on_credential_id", unique: true
    t.index ["user_id"], name: "index_passkeys_on_user_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "passkey_id"
    t.string "token_digest", null: false
    t.string "device", null: false
    t.datetime "last_used_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["passkey_id"], name: "index_sessions_on_passkey_id"
    t.index ["token_digest"], name: "index_sessions_on_token_digest", unique: true
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "passkey_handle", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["passkey_handle"], name: "index_users_on_passkey_handle", unique: true
  end

  add_foreign_key "passkeys", "users"
  add_foreign_key "sessions", "passkeys", on_delete: :nullify
  add_foreign_key "sessions", "users"
end
