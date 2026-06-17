# Mail delivery is configured at delivery time, not boot, so an operator can set
# up email from the admin dashboard (or ENV) and have it take effect immediately.
# RuntimeDeliverySettings reads the resolved config (AppConfig) for each message
# and picks the backend — SMTP or Resend — or disables delivery when email is off
# (accounts then auto-confirm; notifications are skipped). See AppConfig#email_*.
#
# Registered in to_prepare so the autoloadable interceptor class is resolved after
# the app has loaded (and re-registered on reload in development).
Rails.application.config.to_prepare do
  ActionMailer::Base.register_interceptor(RuntimeDeliverySettings)
end
