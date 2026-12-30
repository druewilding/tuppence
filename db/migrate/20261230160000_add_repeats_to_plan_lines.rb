# Whether something can happen several times in a plan, so that it's still possible to say how many once that's one.
class AddRepeatsToPlanLines < ActiveRecord::Migration[8.1]
  def change
    add_column :plan_lines, :repeats, :boolean, null: false, default: false
    up_only { execute "UPDATE plan_lines SET repeats = 1 WHERE times > 1" }
  end
end
