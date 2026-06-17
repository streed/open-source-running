# Singleton row holding instance branding + access-policy settings configured by
# the first-run setup wizard. Secrets and infrastructure (DB, Redis, S3, mail,
# shade keys) stay in ENV; only the values an operator might tweak from the UI
# live here. Read these through AppConfig, never directly.
class Setting < ApplicationRecord
  validates :singleton_guard, inclusion: { in: [ true ] }, uniqueness: true

  # The one settings row, or nil before the wizard has run.
  def self.instance
    first
  end

  def setup_completed?
    setup_completed_at.present?
  end
end
