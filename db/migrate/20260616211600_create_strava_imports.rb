class CreateStravaImports < ActiveRecord::Migration[8.1]
  def change
    create_table :strava_imports do |t|
      t.references :user, null: false, foreign_key: true
      t.integer :status, null: false, default: 0

      t.integer :files_total, null: false, default: 0
      t.integer :activities_created, null: false, default: 0
      t.integer :activities_skipped, null: false, default: 0
      t.integer :files_failed, null: false, default: 0

      # A capped sample of per-file failures ([{file:, error:}, ...]) for the
      # results page; not meant to be exhaustive.
      t.jsonb :failures, null: false, default: []
      t.text :error_message

      t.timestamps
    end
  end
end
