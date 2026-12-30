# Whether money for another account in the plan has got there, which can be days after it left.
class AddArrivedToPlanLines < ActiveRecord::Migration[8.1]
  def change
    add_column :plan_lines, :arrived, :boolean, null: false, default: false
    up_only { execute "UPDATE plan_lines SET arrived = paid WHERE to_account_id IS NOT NULL" }
  end
end
