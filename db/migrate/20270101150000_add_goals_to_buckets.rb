# How much the owner would like to have in a bucket, if they've said.
class AddGoalsToBuckets < ActiveRecord::Migration[8.1]
  def change
    add_column :buckets, :goal_minor_units, :bigint
    add_column :buckets, :goal_currency, :string
  end
end
