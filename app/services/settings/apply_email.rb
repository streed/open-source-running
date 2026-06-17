module Settings
  # Writes email configuration onto the singleton Setting from the admin
  # dashboard. Secrets (smtp_password, resend_api_key) are write-only: a blank
  # field leaves the stored value untouched, so saving the form without re-typing
  # a secret keeps it. When email is pinned via ENV the form is read-only, so this
  # is a no-op for safety. Returns Success(setting) / Failure(errors).
  class ApplyEmail < ApplicationService
    PLAIN = %i[email_backend mail_from smtp_address smtp_user_name smtp_domain smtp_authentication].freeze
    SECRETS = %i[smtp_password resend_api_key].freeze

    def initialize(setting:, attributes:)
      @setting = setting
      @attributes = attributes
    end

    def call
      return Success(@setting) if AppConfig.email_env_pinned?

      @setting.singleton_guard = true
      PLAIN.each { |field| @setting.public_send("#{field}=", @attributes[field].presence) }
      @setting.smtp_port = @attributes[:smtp_port].presence&.to_i
      @setting.smtp_enable_starttls = ActiveModel::Type::Boolean.new.cast(@attributes[:smtp_enable_starttls])
      SECRETS.each do |field|
        value = @attributes[field]
        @setting.public_send("#{field}=", value) if value.present?
      end

      @setting.save!
      Success(@setting)
    rescue ActiveRecord::RecordInvalid
      Failure(@setting.errors)
    end
  end
end
