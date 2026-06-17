class CreateSettings < ActiveRecord::Migration[8.1]
  def change
    create_table :settings do |t|
      # Enforces a single row: every record has singleton_guard = true under a
      # unique index, so a second insert fails.
      t.boolean :singleton_guard, null: false, default: true, index: { unique: true }

      # Branding + access policy configured via the first-run setup wizard. NULL
      # means "not set" — AppConfig falls back to ENV / hardcoded defaults.
      t.string :app_name
      t.string :app_tagline
      t.boolean :multi_user
      t.boolean :registration_enabled
      t.boolean :require_email_confirmation

      # Stamped when the wizard finishes; gates the wizard from running again.
      t.datetime :setup_completed_at

      t.timestamps
    end
  end
end
