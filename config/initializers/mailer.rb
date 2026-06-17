# Mail delivery follows whether email is enabled (see config/initializers/
# app_config.rb, surfaced as AppConfig.email_enabled?). Self-hosters bring their
# own infrastructure — SMTP or Resend — and if they configure neither, email is
# OFF: deliveries are disabled everywhere and account verification / notifications
# are skipped (accounts auto-confirm via AppConfig.require_email_confirmation?).
email_enabled = Rails.application.config.x.email_enabled

# SMTP takes precedence when an address is configured (works in every environment).
if email_enabled && ENV["SMTP_ADDRESS"].present?
  ActiveSupport.on_load(:action_mailer) do
    self.delivery_method = :smtp
    self.smtp_settings = {
      address: ENV["SMTP_ADDRESS"],
      port: Integer(ENV.fetch("SMTP_PORT", "587")),
      domain: ENV["SMTP_DOMAIN"],
      user_name: ENV["SMTP_USERNAME"],
      password: ENV["SMTP_PASSWORD"],
      authentication: ENV.fetch("SMTP_AUTHENTICATION", "plain").to_sym,
      enable_starttls_auto: ActiveModel::Type::Boolean.new.cast(ENV.fetch("SMTP_STARTTLS", "true"))
    }.compact
  end
end

# Email disabled: turn delivery off in all environments so confirmation / reset /
# notification attempts are silently skipped rather than raising (production sets
# raise_delivery_errors = true). When enabled without SMTP, the per-environment
# default applies (letter_opener in dev, Resend in production).
unless email_enabled
  ActiveSupport.on_load(:action_mailer) do
    self.delivery_method = :test
    self.perform_deliveries = false
  end
end
