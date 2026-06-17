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

  # ── Email ───────────────────────────────────────────────────────────────────
  # Email can be configured by ENV or from the admin dashboard (stored encrypted
  # in the Setting row); ENV always wins. Resolved fresh each call so dashboard
  # changes take effect without a restart.

  # Email is enabled when a usable backend resolves. EMAIL_ENABLED=false is a
  # kill switch; EMAIL_ENABLED=true alone never enables email (there'd be nothing
  # to send through), so we can't reach a "confirmation required but undeliverable"
  # state that would silently lock users out.
  def email_enabled?
    email_backend.present?
  end

  # The active mail backend: "smtp", "resend", or nil (off). ENV credentials pin
  # it (SMTP wins, matching historical behaviour); otherwise the dashboard's
  # explicit choice is honoured when its credentials exist.
  def email_backend
    return nil if email_force_disabled?
    return "smtp" if ENV["SMTP_ADDRESS"].present?
    return "resend" if ENV["RESEND_API_KEY"].present?

    case setting&.email_backend
    when "smtp" then smtp_settings[:address].present? ? "smtp" : nil
    when "resend" then resend_api_key.present? ? "resend" : nil
    end
  rescue ActiveRecord::ActiveRecordError
    nil
  end

  # EMAIL_ENABLED=false force-disables email regardless of any configured backend.
  def email_force_disabled?
    ENV.key?("EMAIL_ENABLED") && !ActiveModel::Type::Boolean.new.cast(ENV["EMAIL_ENABLED"])
  end

  def mail_from
    env_or_db("MAIL_FROM", :mail_from, "no-reply@localhost")
  end

  def resend_api_key
    email_resolve("RESEND_API_KEY", :resend_api_key)
  end

  # ActionMailer smtp_settings hash. Blank entries are dropped so Net::SMTP applies
  # its own defaults; a non-numeric SMTP_PORT falls back to 587 rather than raising.
  def smtp_settings
    {
      address: email_resolve("SMTP_ADDRESS", :smtp_address),
      port: Integer(email_resolve("SMTP_PORT", :smtp_port, "587"), exception: false) || 587,
      domain: email_resolve("SMTP_DOMAIN", :smtp_domain),
      user_name: email_resolve("SMTP_USERNAME", :smtp_user_name),
      password: email_resolve("SMTP_PASSWORD", :smtp_password),
      authentication: email_resolve("SMTP_AUTHENTICATION", :smtp_authentication, "plain").to_sym,
      enable_starttls_auto: email_resolve_bool("SMTP_STARTTLS", :smtp_enable_starttls, true)
    }.compact
  end

  # SMTP/Resend credentials are configured via ENV (the classic path) — the
  # dashboard form is shown read-only and the values resolve from ENV only.
  # (EMAIL_ENABLED is a separate on/off override, not a backend source, so it
  # doesn't pin — see email_force_disabled?.)
  def email_env_pinned?
    ENV["SMTP_ADDRESS"].present? || ENV["RESEND_API_KEY"].present?
  end

  # ── Shade analysis (shady.run) ──────────────────────────────────────────────
  # The optional shade integration can be configured by ENV or from the admin
  # dashboard (the API key is stored encrypted in the Setting row); ENV always
  # wins. Resolved fresh each call so dashboard changes take effect without a
  # restart. api_url / timeout stay pure-ENV infra.

  # Shade runs only when the operator turned it on AND a key resolves — otherwise
  # the app degrades gracefully (analyses are "skipped"). Mirrors the historical
  # Shade.enabled? (SHADE_ENABLED && SHADE_API_KEY).
  def shade_enabled?
    shade_on? && shade_api_key.present?
  end

  def shade_api_key
    shade_resolve("SHADE_API_KEY", :shade_api_key)
  end

  def shade_api_url
    ENV.fetch("SHADE_API_URL", "https://shady.run")
  end

  def shade_timeout
    Integer(ENV.fetch("SHADE_TIMEOUT_SECONDS", "45"), exception: false) || 45
  end

  # Shade is pinned via ENV — the dashboard form is shown read-only and both the
  # toggle and key resolve from ENV only, so a partial pin can't mix in a stale
  # dashboard value.
  def shade_env_pinned?
    ENV["SHADE_API_KEY"].present? || ENV.key?("SHADE_ENABLED")
  end

  # ── Integrations (Garmin / Suunto OAuth) ────────────────────────────────────

  # Resolved OAuth credentials for a provider (ENV → DB), as an immutable value
  # object consumed by Integrations.enabled? / oauth_client / OmniAuth.
  def integration(provider)
    key = provider.to_s
    prefix = key.upcase
    Integrations::Credentials.new(
      enabled: env_or_db_bool("#{prefix}_ENABLED", :"#{key}_enabled", false),
      client_id: env_or_db("#{prefix}_CLIENT_ID", :"#{key}_client_id"),
      client_secret: env_or_db("#{prefix}_CLIENT_SECRET", :"#{key}_client_secret"),
      subscription_key: (env_or_db("SUUNTO_SUBSCRIPTION_KEY", :suunto_subscription_key) if key == "suunto")
    )
  end

  # This provider's credentials are pinned via ENV — shown read-only in the dashboard.
  def integration_env_pinned?(provider)
    prefix = provider.to_s.upcase
    ENV["#{prefix}_CLIENT_ID"].present? || ENV["#{prefix}_CLIENT_SECRET"].present? || ENV.key?("#{prefix}_ENABLED")
  end

  # Optional shared secret authenticating this provider's inbound webhooks
  # (ENV <PROVIDER>_WEBHOOK_TOKEN → DB Setting). Blank when unconfigured — the
  # webhook controller then accepts unauthenticated pings (back-compat) but the
  # SSRF/redirect protections still apply. Configuring it closes the forged-ping
  # surface (audit MEDIUM-2). Stored encrypted at rest.
  def webhook_token(provider)
    key = provider.to_s
    env_or_db("#{key.upcase}_WEBHOOK_TOKEN", :"#{key}_webhook_token")
  end

  # This provider's webhook token is pinned via ENV — shown read-only in the dashboard.
  def webhook_token_env_pinned?(provider)
    ENV["#{provider.to_s.upcase}_WEBHOOK_TOKEN"].present?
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

  # Resolve a value by explicit ENV var name then DB column. Unlike `string`, a
  # blank ENV value does NOT win (so an empty SMTP_PASSWORD= doesn't blank out a
  # dashboard-configured one), which is what email/OAuth credentials want. An
  # undecryptable encrypted column (e.g. after a key rotation) resolves to the
  # default rather than raising.
  def env_or_db(env_key, db_attr, default = nil)
    return ENV[env_key] if ENV[env_key].present?

    setting&.public_send(db_attr).presence || default
  rescue ActiveRecord::Encryption::Errors::Decryption
    default
  end

  def env_or_db_bool(env_key, db_attr, default = false)
    cast = ActiveModel::Type::Boolean.new
    return cast.cast(ENV[env_key]) if ENV[env_key].present?

    stored = setting&.public_send(db_attr)
    stored.nil? ? default : cast.cast(stored)
  end

  # Email credentials are all-or-nothing per source: when SMTP/Resend is ENV-pinned
  # the whole block resolves from ENV only, so a partial pin can't silently mix in
  # stale dashboard-stored values. Otherwise behaves like env_or_db.
  def email_resolve(env_key, db_attr, default = nil)
    return ENV[env_key].presence || default if email_env_pinned?

    env_or_db(env_key, db_attr, default)
  end

  def email_resolve_bool(env_key, db_attr, default)
    if email_env_pinned?
      return ENV[env_key].present? ? ActiveModel::Type::Boolean.new.cast(ENV[env_key]) : default
    end

    env_or_db_bool(env_key, db_attr, default)
  end

  # The shade on/off toggle, all-or-nothing per source like email: when ENV pins
  # the integration the toggle resolves from SHADE_ENABLED only (absent ⇒ off).
  def shade_on?
    return ActiveModel::Type::Boolean.new.cast(ENV["SHADE_ENABLED"]) if shade_env_pinned?

    env_or_db_bool("SHADE_ENABLED", :shade_enabled, false)
  end

  def shade_resolve(env_key, db_attr, default = nil)
    return ENV[env_key].presence || default if shade_env_pinned?

    env_or_db(env_key, db_attr, default)
  end

  # The singleton settings row, or nil when it doesn't exist yet or the database
  # isn't reachable (first run, asset precompile, etc.) — callers fall back to
  # ENV/defaults.
  def setting
    Setting.instance
  rescue ActiveRecord::ActiveRecordError
    nil
  end
  private_class_method :string, :boolean, :env_or_db, :env_or_db_bool,
                       :email_resolve, :email_resolve_bool, :shade_on?,
                       :shade_resolve, :setting
end
