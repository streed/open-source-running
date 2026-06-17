class CreateProviderConnections < ActiveRecord::Migration[8.1]
  def change
    create_table :provider_connections do |t|
      t.references :user, null: false, foreign_key: true
      t.string :provider, null: false

      # The provider's stable id for this user (Garmin userId / Suunto username).
      # Stored in the clear so inbound webhooks can look up the connection.
      t.string :external_user_id

      # OAuth tokens — encrypted at rest via ActiveRecord encryption (see the
      # model's `encrypts`). text, because ciphertext is larger than the token.
      t.text :access_token
      t.text :refresh_token
      t.datetime :token_expires_at
      t.string :scopes

      t.integer :status, null: false, default: 0
      t.text :error_message
      t.datetime :last_synced_at

      t.timestamps
    end

    add_index :provider_connections, [ :user_id, :provider ], unique: true
    add_index :provider_connections, [ :provider, :external_user_id ]
  end
end
