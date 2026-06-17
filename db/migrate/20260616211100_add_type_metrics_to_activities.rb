class AddTypeMetricsToActivities < ActiveRecord::Migration[8.1]
  def change
    add_column :activities, :average_grade, :float
    add_column :activities, :vam_meters_per_hour, :float
    add_column :activities, :calorie_model, :string
  end
end
