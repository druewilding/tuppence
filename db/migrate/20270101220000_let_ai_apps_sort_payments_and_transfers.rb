# What AI apps have done to single payments and transfers, so that the owner can see it and undo it.
class LetAiAppsSortPaymentsAndTransfers < ActiveRecord::Migration[8.1]
  def change
    %i[sorting_changes transfer_changes].each do |table|
      create_table table do |t|
        t.references :user, null: false, foreign_key: true
        t.references :connected_app, foreign_key: {on_delete: :nullify}
        t.string :app_name, null: false
        t.json :items, null: false
        t.datetime :undone_at
        t.datetime :created_at, null: false
      end
    end

    add_reference :transfer_rules, :transfer_change, foreign_key: {on_delete: :nullify}
  end
end
