class AddWebhookTokensToSettings < ActiveRecord::Migration[8.0]
  # Optional per-provider shared secret used to authenticate inbound provider
  # webhooks (audit MEDIUM-2). When set (here or via ENV), a webhook must present
  # the matching token or it's rejected, closing the forged-payload BOLA /
  # job-amplification surface. Stored encrypted at rest like the other provider
  # secrets (see Setting#encrypts). text columns to match the encrypted-secret
  # columns already on this table.
  def change
    change_table :settings, bulk: true do |t|
      t.text :garmin_webhook_token
      t.text :suunto_webhook_token
    end
  end
end
