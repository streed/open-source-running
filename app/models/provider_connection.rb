# A user's OAuth link to an external service (Garmin, Suunto). Holds the
# encrypted tokens and sync bookkeeping; all HTTP lives in the Integrations
# services, keeping this model thin (CLAUDE.md rule 5).
class ProviderConnection < ApplicationRecord
  belongs_to :user

  encrypts :access_token
  encrypts :refresh_token

  enum :provider, { garmin: "garmin", suunto: "suunto" }, validate: true
  enum :status, { connected: 0, error: 1, revoked: 2 }, default: :connected

  validates :external_user_id, presence: true
  validates :provider, uniqueness: { scope: :user_id }

  # A given external provider account may be linked (connected) to only one user,
  # so an unauthenticated provider webhook keyed on external_user_id can't route a
  # victim's import into someone else's account (audit D-2 / MEDIUM-1). Backed by a
  # partial unique index for the concurrent case. Only enforced on connected rows
  # so a stale error/revoked link from a prior owner doesn't block a new one.
  validates :external_user_id,
            uniqueness: {
              scope: :provider,
              conditions: -> { connected },
              message: "is already linked to another account"
            },
            if: :connected?

  # Refresh a little before the deadline so a token never expires mid-request.
  REFRESH_WINDOW = 10.minutes

  scope :needing_refresh, -> { connected.where(token_expires_at: ..REFRESH_WINDOW.from_now) }

  def expired?
    token_expires_at.present? && token_expires_at <= Time.current
  end

  def expiring_soon?
    token_expires_at.present? && token_expires_at <= REFRESH_WINDOW.from_now
  end

  def mark_synced!
    update!(last_synced_at: Time.current, status: :connected, error_message: nil)
  end

  def mark_error!(message)
    update!(status: :error, error_message: message.to_s[0, 500])
  end

  # Human label from the provider registry (falls back to a titleized key).
  def label
    Integrations.config(provider)&.label || provider.to_s.titleize
  end
end
