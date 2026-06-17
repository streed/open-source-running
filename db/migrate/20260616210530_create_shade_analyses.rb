class CreateShadeAnalyses < ActiveRecord::Migration[8.1]
  def change
    create_table :shade_analyses do |t|
      t.references :activity, null: false, foreign_key: true, index: { unique: true }

      t.integer  :status, null: false, default: 0
      t.integer  :point_count
      t.jsonb    :counts, null: false, default: {}
      t.float    :distance_meters
      t.float    :shade_percent
      t.float    :sun_percent
      t.string   :dem_source
      t.string   :canopy_source
      t.string   :schema_version
      t.jsonb    :route_geojson
      t.jsonb    :elevation_profile
      t.jsonb    :warnings, null: false, default: []
      t.datetime :recorded_start
      t.datetime :recorded_end
      t.text     :error_message

      t.timestamps
    end
  end
end
