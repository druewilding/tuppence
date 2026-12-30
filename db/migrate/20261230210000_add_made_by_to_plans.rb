# The AI app that made a plan, if the owner didn't make it themselves.
class AddMadeByToPlans < ActiveRecord::Migration[8.1]
  def change
    add_column :plans, :made_by, :string
  end
end
