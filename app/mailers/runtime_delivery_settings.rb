# Applies the operator's current email configuration (ENV → DB Setting, via
# AppConfig) to every outgoing message at delivery time. This is what lets email
# be set up from the admin dashboard and take effect without a restart, instead
# of being frozen at boot. Registered as an ActionMailer interceptor in
# config/initializers/mailer.rb.
#
# Interceptors run before the message is handed to its delivery method, so we can
# both pick the backend and turn delivery off entirely when no backend is
# configured (the historical "email off" behaviour: confirmations/notifications
# are silently skipped rather than raising).
class RuntimeDeliverySettings
  def self.delivering_email(message)
    # Leave the test adapter alone so the suite never opens a real SMTP/HTTP
    # connection even when a spec configures a backend; ActionMailer test mode
    # already captures mail to ActionMailer::Base.deliveries.
    return if message.delivery_method.is_a?(Mail::TestMailer)

    unless AppConfig.email_enabled?
      message.perform_deliveries = false
      return
    end

    case AppConfig.email_backend
    when "smtp"
      message.delivery_method(:smtp, AppConfig.smtp_settings)
    when "resend"
      Resend.api_key = AppConfig.resend_api_key
      message.delivery_method(Resend::Mailer)
    else
      message.perform_deliveries = false
    end
  end
end
