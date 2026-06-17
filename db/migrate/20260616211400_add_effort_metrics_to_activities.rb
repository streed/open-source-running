class AddEffortMetricsToActivities < ActiveRecord::Migration[8.1]
  def change
    add_column :activities, :relative_effort, :integer
    add_column :activities, :hr_zone_seconds, :jsonb, null: false, default: []
  end
end
