class ApplicationMailer < ActionMailer::Base
  # Resolved at send time (ENV → DB Setting) so the From address can be set from
  # the admin dashboard without a restart.
  default from: -> { AppConfig.mail_from }
  layout "mailer"
end
