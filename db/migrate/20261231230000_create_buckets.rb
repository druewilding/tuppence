# Money that builds up for something, such as presents. It's only a label on what's in the owner's accounts already, so it isn't in the ledger.
class CreateBuckets < ActiveRecord::Migration[8.1]
  def change
    create_table :buckets do |t|
      t.references :user, null: false, foreign_key: true
      t.string :name, null: false
      t.string :emoji
      # Payments in it come out of the bucket, from this day and moment.
      t.references :category, foreign_key: {to_table: :accounts, on_delete: :nullify}, index: {unique: true}
      t.date :counts_from, null: false
      t.datetime :counts_since, null: false
      t.timestamps
    end

    # What each new plan puts in, for each month it lasts.
    create_table :bucket_amounts do |t|
      t.references :bucket, null: false, foreign_key: {on_delete: :cascade}, index: false
      t.references :account, null: false, foreign_key: {on_delete: :cascade}
      t.bigint :minor_units, null: false
      t.index [:bucket_id, :account_id], unique: true
    end

    add_reference :plan_lines, :bucket, foreign_key: {on_delete: :nullify}

    # What was put in, or taken out if it's less than zero.
    create_table :bucket_entries do |t|
      t.references :bucket, null: false, foreign_key: {on_delete: :cascade}
      t.references :account, null: false, foreign_key: {on_delete: :cascade}
      t.references :plan, foreign_key: {on_delete: :nullify}
      t.references :plan_line, foreign_key: {on_delete: :nullify}, index: {unique: true}
      t.bigint :minor_units, null: false
      t.string :name, null: false
      t.date :made_on, null: false
      t.datetime :created_at, null: false
    end
  end
end
