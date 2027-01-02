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

ActiveRecord::Schema[8.1].define(version: 2027_01_03_000000) do
  create_table "about_changes", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "connected_app_id"
    t.string "app_name", null: false
    t.text "before"
    t.text "after"
    t.datetime "undone_at"
    t.datetime "created_at", null: false
    t.index ["connected_app_id"], name: "index_about_changes_on_connected_app_id"
    t.index ["user_id"], name: "index_about_changes_on_user_id"
  end

  create_table "accounts", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "kind", null: false
    t.string "name", null: false
    t.string "currency"
    t.date "opened_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.date "closed_on"
    t.string "emoji"
    t.boolean "starred", default: false, null: false
    t.index ["user_id", "kind", "name"], name: "index_accounts_on_user_id_and_kind_and_name", unique: true
    t.check_constraint "(currency IS NULL) = (opened_on IS NULL)", name: "accounts_opened_on"
    t.check_constraint "(kind IN ('spending', 'income', 'opening', 'exchange', 'unseen')) = (currency IS NULL)", name: "accounts_currency"
  end

  create_table "backups", force: :cascade do |t|
    t.string "name"
    t.integer "bytes"
    t.string "error"
    t.datetime "created_at", null: false
    t.index ["created_at"], name: "index_backups_on_created_at"
  end

  create_table "bank_accounts", force: :cascade do |t|
    t.integer "bank_connection_id", null: false
    t.integer "account_id"
    t.string "uid"
    t.string "identification_hash", null: false
    t.string "label", null: false
    t.string "number_ending"
    t.string "currency", null: false
    t.string "kind", null: false
    t.boolean "sets_start", default: false, null: false
    t.datetime "fetching_since"
    t.datetime "last_fetched_at"
    t.integer "last_added"
    t.integer "last_unreadable"
    t.string "problem"
    t.bigint "balance_minor_units"
    t.date "balance_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "fetch_token"
    t.datetime "last_tried_at"
    t.json "history"
    t.datetime "history_fetched_at"
    t.date "missing_from"
    t.date "missing_until"
    t.index ["account_id"], name: "index_bank_accounts_on_account_id", unique: true
    t.index ["bank_connection_id"], name: "index_bank_accounts_on_bank_connection_id"
    t.index ["identification_hash"], name: "index_bank_accounts_on_identification_hash"
  end

  create_table "bank_connections", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "bank_name", null: false
    t.string "country", null: false
    t.string "state_digest"
    t.string "session_id"
    t.datetime "valid_until"
    t.datetime "ended_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "tokens"
    t.index ["state_digest"], name: "index_bank_connections_on_state_digest", unique: true
    t.index ["user_id"], name: "index_bank_connections_on_user_id"
  end

  create_table "bank_transactions", force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "movement_id"
    t.date "date", null: false
    t.bigint "minor_units", null: false
    t.json "details", null: false
    t.datetime "created_at", null: false
    t.string "source", default: "", null: false
    t.boolean "too_early", default: false, null: false
    t.string "description_before"
    t.date "date_before"
    t.json "kept_apart_from", default: [], null: false
    t.boolean "kept_from_rules_before", default: false, null: false
    t.text "note_before"
    t.index ["account_id", "date"], name: "index_bank_transactions_on_account_id_and_date"
    t.index ["movement_id", "account_id"], name: "index_bank_transactions_on_movement_id_and_account_id"
  end

  create_table "bucket_amounts", force: :cascade do |t|
    t.integer "bucket_id", null: false
    t.integer "account_id", null: false
    t.bigint "minor_units", null: false
    t.index ["account_id"], name: "index_bucket_amounts_on_account_id"
    t.index ["bucket_id", "account_id"], name: "index_bucket_amounts_on_bucket_id_and_account_id", unique: true
  end

  create_table "bucket_changes", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "connected_app_id"
    t.string "app_name", null: false
    t.json "items", null: false
    t.datetime "undone_at"
    t.datetime "created_at", null: false
    t.index ["connected_app_id"], name: "index_bucket_changes_on_connected_app_id"
    t.index ["user_id"], name: "index_bucket_changes_on_user_id"
  end

  create_table "bucket_entries", force: :cascade do |t|
    t.integer "bucket_id", null: false
    t.integer "account_id", null: false
    t.integer "plan_id"
    t.integer "plan_line_id"
    t.bigint "minor_units", null: false
    t.string "name", null: false
    t.date "made_on", null: false
    t.datetime "created_at", null: false
    t.integer "bucket_change_id"
    t.index ["account_id"], name: "index_bucket_entries_on_account_id"
    t.index ["bucket_change_id"], name: "index_bucket_entries_on_bucket_change_id"
    t.index ["bucket_id"], name: "index_bucket_entries_on_bucket_id"
    t.index ["plan_id"], name: "index_bucket_entries_on_plan_id"
    t.index ["plan_line_id"], name: "index_bucket_entries_on_plan_line_id", unique: true
  end

  create_table "buckets", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "name", null: false
    t.string "emoji"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "goal_minor_units"
    t.string "goal_currency"
    t.index ["user_id"], name: "index_buckets_on_user_id"
  end

  create_table "category_rules", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "category_id", null: false
    t.string "words", null: false
    t.string "currency"
    t.bigint "at_least_minor_units"
    t.bigint "at_most_minor_units"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "rule_change_id"
    t.string "shop_type"
    t.boolean "money_in_too", default: false, null: false
    t.boolean "whole_words", default: false, null: false
    t.index ["category_id"], name: "index_category_rules_on_category_id"
    t.index ["rule_change_id"], name: "index_category_rules_on_rule_change_id"
    t.index ["user_id"], name: "index_category_rules_on_user_id"
    t.check_constraint "(currency IS NULL) = (at_least_minor_units IS NULL AND at_most_minor_units IS NULL)", name: "category_rules_currency"
  end

  create_table "connected_apps", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "application_id", null: false
    t.datetime "last_used_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "sees_names", default: false, null: false
    t.string "tuppence_version"
    t.index ["application_id"], name: "index_connected_apps_on_application_id"
    t.index ["user_id"], name: "index_connected_apps_on_user_id"
  end

  create_table "entries", force: :cascade do |t|
    t.integer "movement_id", null: false
    t.integer "account_id", null: false
    t.bigint "minor_units", null: false
    t.string "currency", null: false
    t.index ["account_id"], name: "index_entries_on_account_id"
    t.index ["movement_id"], name: "index_entries_on_movement_id"
    t.check_constraint "minor_units <> 0", name: "entries_minor_units"
  end

  create_table "expected_payments", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "account_id", null: false
    t.integer "category_id"
    t.integer "movement_id"
    t.integer "connected_app_id"
    t.string "name", null: false
    t.bigint "minor_units", null: false
    t.date "paid_on", null: false
    t.string "made_by"
    t.boolean "sorted_it", default: false, null: false
    t.json "not_these", default: [], null: false
    t.datetime "ticked_at"
    t.string "ticked_by"
    t.datetime "removed_at"
    t.string "removed_by"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "note"
    t.text "payment_note_before"
    t.index ["account_id"], name: "index_expected_payments_on_account_id"
    t.index ["category_id"], name: "index_expected_payments_on_category_id"
    t.index ["connected_app_id"], name: "index_expected_payments_on_connected_app_id"
    t.index ["movement_id"], name: "index_expected_payments_on_movement_id", unique: true
    t.index ["user_id"], name: "index_expected_payments_on_user_id"
    t.check_constraint "minor_units > 0", name: "expected_payments_minor_units"
  end

  create_table "file_imports", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "account_id"
    t.string "fingerprint", null: false
    t.json "payments", default: [], null: false
    t.date "first_on", null: false
    t.date "last_on", null: false
    t.bigint "opening_minor_units", null: false
    t.bigint "closing_minor_units", null: false
    t.json "gaps", default: [], null: false
    t.integer "added"
    t.datetime "imported_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "importing_since"
    t.string "import_token"
    t.string "problem"
    t.index ["account_id"], name: "index_file_imports_on_account_id"
    t.index ["user_id", "fingerprint"], name: "index_file_imports_on_user_id_and_fingerprint"
    t.index ["user_id"], name: "index_file_imports_on_user_id"
  end

  create_table "movements", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "kind", null: false
    t.date "date", null: false
    t.string "description", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "transfer_rule_id"
    t.integer "category_rule_id"
    t.boolean "kept_from_rules", default: false, null: false
    t.text "note"
    t.index ["category_rule_id"], name: "index_movements_on_category_rule_id"
    t.index ["transfer_rule_id"], name: "index_movements_on_transfer_rule_id"
    t.index ["user_id", "date"], name: "index_movements_on_user_id_and_date"
  end

  create_table "name_changes", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "connected_app_id"
    t.string "app_name", null: false
    t.json "items", null: false
    t.datetime "undone_at"
    t.datetime "created_at", null: false
    t.index ["connected_app_id"], name: "index_name_changes_on_connected_app_id"
    t.index ["user_id"], name: "index_name_changes_on_user_id"
  end

  create_table "note_changes", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "connected_app_id"
    t.string "app_name", null: false
    t.json "items", null: false
    t.datetime "undone_at"
    t.datetime "created_at", null: false
    t.index ["connected_app_id"], name: "index_note_changes_on_connected_app_id"
    t.index ["user_id"], name: "index_note_changes_on_user_id"
  end

  create_table "oauth_access_grants", force: :cascade do |t|
    t.integer "connected_app_id", null: false
    t.integer "resource_owner_id", null: false
    t.integer "application_id", null: false
    t.string "token", null: false
    t.integer "expires_in", null: false
    t.text "redirect_uri", null: false
    t.string "scopes", default: "", null: false
    t.text "resource", null: false
    t.string "code_challenge", null: false
    t.string "code_challenge_method", null: false
    t.integer "access_token_id"
    t.datetime "created_at", null: false
    t.datetime "revoked_at"
    t.index ["access_token_id"], name: "index_oauth_access_grants_on_access_token_id"
    t.index ["application_id"], name: "index_oauth_access_grants_on_application_id"
    t.index ["connected_app_id"], name: "index_oauth_access_grants_on_connected_app_id"
    t.index ["resource_owner_id"], name: "index_oauth_access_grants_on_resource_owner_id"
    t.index ["token"], name: "index_oauth_access_grants_on_token", unique: true
  end

  create_table "oauth_access_tokens", force: :cascade do |t|
    t.integer "connected_app_id", null: false
    t.integer "resource_owner_id", null: false
    t.integer "application_id", null: false
    t.string "token", null: false
    t.string "refresh_token"
    t.string "refresh_token_scopes"
    t.integer "expires_in", null: false
    t.string "scopes", null: false
    t.text "resource", null: false
    t.datetime "created_at", null: false
    t.datetime "revoked_at"
    t.index ["application_id"], name: "index_oauth_access_tokens_on_application_id"
    t.index ["connected_app_id"], name: "index_oauth_access_tokens_on_connected_app_id"
    t.index ["refresh_token"], name: "index_oauth_access_tokens_on_refresh_token", unique: true
    t.index ["resource_owner_id"], name: "index_oauth_access_tokens_on_resource_owner_id"
    t.index ["token"], name: "index_oauth_access_tokens_on_token", unique: true
  end

  create_table "oauth_applications", force: :cascade do |t|
    t.string "name", null: false
    t.string "uid", null: false
    t.string "secret", null: false
    t.text "redirect_uri", null: false
    t.string "scopes", default: "", null: false
    t.boolean "confidential", default: true, null: false
    t.datetime "client_id_metadata_materialized_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["uid"], name: "index_oauth_applications_on_uid", unique: true
  end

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

  create_table "plan_accounts", force: :cascade do |t|
    t.integer "plan_id", null: false
    t.integer "account_id", null: false
    t.date "account_opened_on"
    t.index ["account_id"], name: "index_plan_accounts_on_account_id"
    t.index ["plan_id", "account_id"], name: "index_plan_accounts_on_plan_id_and_account_id", unique: true
    t.index ["plan_id"], name: "index_plan_accounts_on_plan_id"
  end

  create_table "plan_changes", force: :cascade do |t|
    t.integer "plan_id", null: false
    t.integer "connected_app_id"
    t.string "app_name", null: false
    t.json "items", null: false
    t.datetime "undone_at"
    t.datetime "created_at", null: false
    t.index ["connected_app_id"], name: "index_plan_changes_on_connected_app_id"
    t.index ["plan_id"], name: "index_plan_changes_on_plan_id"
  end

  create_table "plan_lines", force: :cascade do |t|
    t.integer "plan_id", null: false
    t.integer "account_id", null: false
    t.integer "to_account_id"
    t.integer "category_id"
    t.string "kind", null: false
    t.string "name", null: false
    t.bigint "minor_units", default: 0, null: false
    t.bigint "arriving_minor_units"
    t.integer "times", default: 1, null: false
    t.boolean "paid", default: false, null: false
    t.date "due_on"
    t.string "regular_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "repeats", default: false, null: false
    t.boolean "arrived", default: false, null: false
    t.integer "plan_change_id"
    t.integer "bucket_id"
    t.index ["account_id"], name: "index_plan_lines_on_account_id"
    t.index ["bucket_id"], name: "index_plan_lines_on_bucket_id"
    t.index ["category_id"], name: "index_plan_lines_on_category_id"
    t.index ["plan_change_id"], name: "index_plan_lines_on_plan_change_id"
    t.index ["plan_id"], name: "index_plan_lines_on_plan_id"
    t.index ["to_account_id"], name: "index_plan_lines_on_to_account_id"
  end

  create_table "plans", force: :cascade do |t|
    t.integer "user_id", null: false
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "made_by"
    t.index ["user_id"], name: "index_plans_on_user_id"
  end

  create_table "rule_changes", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "app_name", null: false
    t.string "kind", null: false
    t.json "rules", null: false
    t.datetime "undone_at"
    t.datetime "created_at", null: false
    t.index ["user_id"], name: "index_rule_changes_on_user_id"
  end

  create_table "sent_forms", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "key", null: false
    t.string "digest", null: false
    t.datetime "created_at", null: false
    t.index ["user_id", "key"], name: "index_sent_forms_on_user_id_and_key", unique: true
    t.index ["user_id"], name: "index_sent_forms_on_user_id"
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

  create_table "sorting_changes", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "connected_app_id"
    t.string "app_name", null: false
    t.json "items", null: false
    t.datetime "undone_at"
    t.datetime "created_at", null: false
    t.index ["connected_app_id"], name: "index_sorting_changes_on_connected_app_id"
    t.index ["user_id"], name: "index_sorting_changes_on_user_id"
  end

  create_table "transfer_changes", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "connected_app_id"
    t.string "app_name", null: false
    t.json "items", null: false
    t.datetime "undone_at"
    t.datetime "created_at", null: false
    t.index ["connected_app_id"], name: "index_transfer_changes_on_connected_app_id"
    t.index ["user_id"], name: "index_transfer_changes_on_user_id"
  end

  create_table "transfer_rules", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "from_account_id", null: false
    t.integer "to_account_id", null: false
    t.string "leaving_words", null: false
    t.string "arriving_words", null: false
    t.boolean "accepted", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "transfer_change_id"
    t.index ["from_account_id", "to_account_id", "leaving_words", "arriving_words"], name: "index_transfer_rules_on_accounts_and_words", unique: true
    t.index ["from_account_id"], name: "index_transfer_rules_on_from_account_id"
    t.index ["to_account_id"], name: "index_transfer_rules_on_to_account_id"
    t.index ["transfer_change_id"], name: "index_transfer_rules_on_transfer_change_id"
    t.index ["user_id"], name: "index_transfer_rules_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "passkey_handle", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "ai_features", default: true, null: false
    t.boolean "number_labels", default: true, null: false
    t.string "main_currency"
    t.string "ai_style", default: "cheeky", null: false
    t.text "ai_style_words"
    t.text "about_owner"
    t.index ["passkey_handle"], name: "index_users_on_passkey_handle", unique: true
  end

  add_foreign_key "about_changes", "connected_apps", on_delete: :nullify
  add_foreign_key "about_changes", "users"
  add_foreign_key "accounts", "users"
  add_foreign_key "bank_accounts", "accounts", on_delete: :nullify
  add_foreign_key "bank_accounts", "bank_connections"
  add_foreign_key "bank_connections", "users"
  add_foreign_key "bank_transactions", "accounts", on_delete: :cascade
  add_foreign_key "bank_transactions", "movements", on_delete: :nullify
  add_foreign_key "bucket_amounts", "accounts", on_delete: :cascade
  add_foreign_key "bucket_amounts", "buckets", on_delete: :cascade
  add_foreign_key "bucket_changes", "connected_apps", on_delete: :nullify
  add_foreign_key "bucket_changes", "users"
  add_foreign_key "bucket_entries", "accounts", on_delete: :cascade
  add_foreign_key "bucket_entries", "bucket_changes", on_delete: :nullify
  add_foreign_key "bucket_entries", "buckets", on_delete: :cascade
  add_foreign_key "bucket_entries", "plan_lines", on_delete: :nullify
  add_foreign_key "bucket_entries", "plans", on_delete: :nullify
  add_foreign_key "buckets", "users"
  add_foreign_key "category_rules", "accounts", column: "category_id", on_delete: :cascade
  add_foreign_key "category_rules", "rule_changes", on_delete: :nullify
  add_foreign_key "category_rules", "users"
  add_foreign_key "connected_apps", "oauth_applications", column: "application_id"
  add_foreign_key "connected_apps", "users"
  add_foreign_key "entries", "accounts"
  add_foreign_key "entries", "movements", on_delete: :cascade
  add_foreign_key "expected_payments", "accounts", column: "category_id", on_delete: :nullify
  add_foreign_key "expected_payments", "accounts", on_delete: :cascade
  add_foreign_key "expected_payments", "connected_apps", on_delete: :nullify
  add_foreign_key "expected_payments", "movements", on_delete: :nullify
  add_foreign_key "expected_payments", "users"
  add_foreign_key "file_imports", "accounts", on_delete: :cascade
  add_foreign_key "file_imports", "users"
  add_foreign_key "movements", "category_rules", on_delete: :nullify
  add_foreign_key "movements", "transfer_rules", on_delete: :nullify
  add_foreign_key "movements", "users"
  add_foreign_key "name_changes", "connected_apps", on_delete: :nullify
  add_foreign_key "name_changes", "users"
  add_foreign_key "note_changes", "connected_apps", on_delete: :nullify
  add_foreign_key "note_changes", "users"
  add_foreign_key "oauth_access_grants", "connected_apps", on_delete: :cascade
  add_foreign_key "oauth_access_grants", "oauth_applications", column: "application_id"
  add_foreign_key "oauth_access_grants", "users", column: "resource_owner_id"
  add_foreign_key "oauth_access_tokens", "connected_apps", on_delete: :cascade
  add_foreign_key "oauth_access_tokens", "oauth_applications", column: "application_id"
  add_foreign_key "oauth_access_tokens", "users", column: "resource_owner_id"
  add_foreign_key "passkeys", "users"
  add_foreign_key "plan_accounts", "accounts", on_delete: :cascade
  add_foreign_key "plan_accounts", "plans", on_delete: :cascade
  add_foreign_key "plan_changes", "connected_apps", on_delete: :nullify
  add_foreign_key "plan_changes", "plans", on_delete: :cascade
  add_foreign_key "plan_lines", "accounts", column: "category_id", on_delete: :nullify
  add_foreign_key "plan_lines", "accounts", column: "to_account_id", on_delete: :nullify
  add_foreign_key "plan_lines", "accounts", on_delete: :cascade
  add_foreign_key "plan_lines", "buckets", on_delete: :nullify
  add_foreign_key "plan_lines", "plan_changes", on_delete: :nullify
  add_foreign_key "plan_lines", "plans", on_delete: :cascade
  add_foreign_key "plans", "users"
  add_foreign_key "rule_changes", "users"
  add_foreign_key "sent_forms", "users"
  add_foreign_key "sessions", "passkeys", on_delete: :nullify
  add_foreign_key "sessions", "users"
  add_foreign_key "sorting_changes", "connected_apps", on_delete: :nullify
  add_foreign_key "sorting_changes", "users"
  add_foreign_key "transfer_changes", "connected_apps", on_delete: :nullify
  add_foreign_key "transfer_changes", "users"
  add_foreign_key "transfer_rules", "accounts", column: "from_account_id", on_delete: :cascade
  add_foreign_key "transfer_rules", "accounts", column: "to_account_id", on_delete: :cascade
  add_foreign_key "transfer_rules", "transfer_changes", on_delete: :nullify
  add_foreign_key "transfer_rules", "users"
end
