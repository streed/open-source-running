# Instance-level configuration. Branding and access-policy settings resolve at
# request time through AppConfig (explicit ENV → DB Setting set in the first-run
# wizard → hardcoded default), so this initializer only computes the one value
# that is fixed for the process lifetime: whether email delivery is configured.
#
# Read config everywhere through AppConfig — never ENV or config.x directly.
Rails.application.config.x.tap do |x|
  cast = ActiveModel::Type::Boolean.new

  # Email is "enabled" when a delivery backend is configured (SMTP takes
  # precedence over Resend), or forced on/off via EMAIL_ENABLED. When disabled the
  # app sends no mail: accounts auto-confirm and email notifications are skipped,
  # so self-hosters can run with no mail infrastructure at all. See
  # config/initializers/mailer.rb for how the delivery method follows this flag.
  x.email_enabled =
    if ENV.key?("EMAIL_ENABLED")
      cast.cast(ENV["EMAIL_ENABLED"])
    else
      ENV["SMTP_ADDRESS"].present? || ENV["RESEND_API_KEY"].present?
    end
end
