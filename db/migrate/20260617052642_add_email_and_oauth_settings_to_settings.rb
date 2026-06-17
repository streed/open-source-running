class AddEmailAndOauthSettingsToSettings < ActiveRecord::Migration[8.1]
  def change
    change_table :settings, bulk: true do |t|
      # Email delivery. Secrets (smtp_password, resend_api_key) are encrypted at
      # rest by the model; encrypted payloads need text, not a 255-char string.
      t.string :email_backend          # "smtp" | "resend" | nil
      t.string :mail_from
      t.string :smtp_address
      t.integer :smtp_port
      t.string :smtp_user_name
      t.text :smtp_password
      t.string :smtp_domain
      t.string :smtp_authentication
      t.boolean :smtp_enable_starttls
      t.text :resend_api_key

      # OAuth credentials for the optional Garmin / Suunto import integrations.
      t.boolean :garmin_enabled
      t.string :garmin_client_id
      t.text :garmin_client_secret
      t.boolean :suunto_enabled
      t.string :suunto_client_id
      t.text :suunto_client_secret
      t.text :suunto_subscription_key
    end
  end
end
