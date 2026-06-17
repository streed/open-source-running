class AddShadeSettingsToSettings < ActiveRecord::Migration[8.1]
  def change
    change_table :settings, bulk: true do |t|
      # Optional shade.run integration, configurable from the admin dashboard.
      # The API key is encrypted at rest by the model (encrypted payloads need
      # text, not a 255-char string); ENV (SHADE_ENABLED / SHADE_API_KEY) wins.
      t.boolean :shade_enabled
      t.text :shade_api_key
    end
  end
end
