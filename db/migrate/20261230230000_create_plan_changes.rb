# What AI apps have changed in a plan, so that the owner can see it and undo it.
class CreatePlanChanges < ActiveRecord::Migration[8.1]
  def change
    create_table :plan_changes do |t|
      t.references :plan, null: false, foreign_key: {on_delete: :cascade}
      t.references :connected_app, foreign_key: {on_delete: :nullify}
      t.string :app_name, null: false
      t.json :items, null: false
      t.datetime :undone_at
      t.datetime :created_at, null: false
    end
    # The change that added a line, if an app did and the owner hasn't changed it since.
    add_reference :plan_lines, :plan_change, foreign_key: {on_delete: :nullify}
  end
end
