class CreateBackups < ActiveRecord::Migration[8.1]
  def change
    create_table :backups do |t|
      t.string :name
      t.integer :bytes
      t.string :error
      t.datetime :created_at, null: false, index: true
    end
  end
end
