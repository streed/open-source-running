# Singleton row holding instance branding, access policy, and (optionally) email,
# OAuth, and shade-analysis credentials configured from the setup wizard or admin
# dashboard. Pure infrastructure (DB, Redis, S3) stays in ENV; everything stored
# here can also be pinned via ENV, which always wins. Read these through AppConfig,
# never directly. Secrets are encrypted at rest.
class Setting < ApplicationRecord
  # Operator-supplied secrets are encrypted at rest, like provider OAuth tokens
  # (see active_record_encryption.rb).
  encrypts :smtp_password, :resend_api_key,
           :garmin_client_secret, :suunto_client_secret, :suunto_subscription_key,
           :garmin_webhook_token, :suunto_webhook_token,
           :shade_api_key

  validates :singleton_guard, inclusion: { in: [ true ] }, uniqueness: true

  # The one settings row, or nil before the wizard has run.
  def self.instance
    first
  end

  def setup_completed?
    setup_completed_at.present?
  end

  # Whether an encrypted secret is set, without raising if the stored ciphertext
  # can't be decrypted (e.g. after a key rotation) — so the admin forms still
  # render and the operator can re-enter it. Mirrors AppConfig's degradation.
  def secret_present?(attribute)
    public_send(attribute).present?
  rescue ActiveRecord::Encryption::Errors::Decryption
    false
  end
end
