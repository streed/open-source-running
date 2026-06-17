class CreateActivityStreams < ActiveRecord::Migration[8.1]
  def change
    create_table :activity_streams do |t|
      t.references :activity, null: false, foreign_key: true, index: { unique: true }
      t.jsonb   :data, null: false, default: {}
      t.integer :point_count, null: false, default: 0
      t.timestamps
    end
  end
end
