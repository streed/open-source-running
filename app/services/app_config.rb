# Convenience reader for instance configuration. Use this everywhere instead of
# reading ENV or Rails.application.config.x directly.
#
# Branding and access-policy settings resolve with this precedence:
#
#   1. an explicitly-set ENV var (operator pins it; shown read-only in the wizard)
#   2. the singleton DB Setting written by the first-run setup wizard
#   3. a hardcoded default
#
# This lets the same image be configured purely by env (e.g. Railway) or
# interactively through the setup wizard (local/home install), without branching
# on hosted-vs-self-host.
module AppConfig
  module_function

  # ENV var backing each overridable setting.
  ENV_KEYS = {
    app_name: "APP_NAME",
    app_tagline: "APP_TAGLINE",
    multi_user: "MULTI_USER_MODE",
    registration_enabled: "REGISTRATION_ENABLED",
    require_email_confirmation: "REQUIRE_EMAIL_CONFIRMATION"
  }.freeze

  def name
    string(:app_name, "Open Source Running")
  end

  def tagline
    string(:app_tagline, "Open-source running stats with shade analysis")
  end

  def multi_user?
    boolean(:multi_user, true)
  end

  def require_email_confirmation?
    # Can't require a confirmation we have no way to send.
    return false unless email_enabled?

    boolean(:require_email_confirmation, false)
  end

  # Registration is open when enabled by the operator AND either we are in
  # multi-user mode or no account exists yet (single-user first-run). This is how
  # "lock signups after the first user" works: single-user mode + one account.
  def registration_enabled?
    return false unless boolean(:registration_enabled, true)
    return true if multi_user?

    User.count.zero?
  end

  # Whether a mail backend is configured (computed once at boot, env-only).
  def email_enabled?
    Rails.application.config.x.email_enabled
  end

  # True once the first-run setup wizard has finished. Also true for legacy
  # installs that already have accounts but predate the wizard, so an existing
  # instance is never forced back through setup.
  def setup_completed?
    return true if setting&.setup_completed?

    User.exists?
  rescue ActiveRecord::ActiveRecordError
    false
  end

  # An operator-pinned ENV var wins over the wizard and is rendered read-only in
  # the setup form.
  def env_locked?(key)
    ENV.key?(ENV_KEYS.fetch(key))
  end

  # ── resolution helpers ──────────────────────────────────────────────────────

  def string(key, default)
    env = ENV_KEYS.fetch(key)
    return ENV[env] if ENV.key?(env)

    setting&.public_send(key).presence || default
  end

  def boolean(key, default)
    cast = ActiveModel::Type::Boolean.new
    env = ENV_KEYS.fetch(key)
    return cast.cast(ENV[env]) if ENV.key?(env)

    stored = setting&.public_send(key)
    return cast.cast(stored) unless stored.nil?

    default
  end

  # The singleton settings row, or nil when it doesn't exist yet or the database
  # isn't reachable (first run, asset precompile, etc.) — callers fall back to
  # ENV/defaults.
  def setting
    Setting.instance
  rescue ActiveRecord::ActiveRecordError
    nil
  end
  private_class_method :string, :boolean, :setting
end
