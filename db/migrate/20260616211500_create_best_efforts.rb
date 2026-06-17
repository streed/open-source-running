class CreateBestEfforts < ActiveRecord::Migration[8.1]
  def change
    create_table :best_efforts do |t|
      t.references :activity, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.integer  :distance_meters, null: false
      t.string   :distance_name, null: false
      t.integer  :elapsed_time_seconds, null: false
      t.datetime :started_at
      t.timestamps
    end

    add_index :best_efforts, [ :user_id, :distance_meters, :elapsed_time_seconds ]
    add_index :best_efforts, [ :activity_id, :distance_meters ]
  end
end
