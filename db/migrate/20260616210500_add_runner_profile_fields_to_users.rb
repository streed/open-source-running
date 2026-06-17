class AddRunnerProfileFieldsToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :unit_preference, :string, null: false, default: "metric"
    add_column :users, :time_zone, :string, null: false, default: "UTC"
    add_column :users, :weight_kg, :decimal, precision: 5, scale: 2
    add_column :users, :max_heart_rate, :integer
    add_column :users, :resting_heart_rate, :integer
    add_column :users, :threshold_pace_seconds, :integer
  end
end
