class CreateActivities < ActiveRecord::Migration[8.1]
  def change
    create_table :activities do |t|
      t.references :user, null: false, foreign_key: true

      t.string  :title
      t.text    :description
      t.string  :activity_type, null: false, default: "run"
      t.integer :status, null: false, default: 0
      t.datetime :started_at
      t.string   :time_zone

      t.float   :distance_meters
      t.integer :elapsed_time_seconds
      t.integer :moving_time_seconds

      t.float   :elevation_gain_meters
      t.float   :elevation_loss_meters
      t.float   :min_elevation_meters
      t.float   :max_elevation_meters

      t.float   :average_speed_mps
      t.float   :max_speed_mps
      t.float   :gap_seconds_per_km

      t.integer :average_heart_rate
      t.integer :max_heart_rate
      t.integer :average_cadence
      t.integer :calories

      t.jsonb   :bounds, null: false, default: {}
      t.jsonb   :splits, null: false, default: []

      t.string  :source_filename
      t.text    :processing_error

      t.timestamps
    end

    add_index :activities, [ :user_id, :started_at ]
    add_index :activities, :status
  end
end
