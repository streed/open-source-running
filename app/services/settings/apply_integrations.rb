module Settings
  # Writes one provider's OAuth credentials onto the singleton Setting from the
  # admin dashboard. The client_secret (and Suunto subscription key) are
  # write-only: blank leaves the stored value untouched. A provider pinned via
  # ENV is read-only, so this is a no-op for it. Returns Success(setting) /
  # Failure(errors).
  class ApplyIntegrations < ApplicationService
    def initialize(setting:, provider:, attributes:)
      @setting = setting
      @provider = provider.to_s
      @attributes = attributes
    end

    def call
      return Success(@setting) if AppConfig.integration_env_pinned?(@provider)

      @setting.singleton_guard = true
      @setting.public_send("#{@provider}_enabled=", ActiveModel::Type::Boolean.new.cast(@attributes[:enabled]))
      @setting.public_send("#{@provider}_client_id=", @attributes[:client_id].presence)
      write_secret("#{@provider}_client_secret", @attributes[:client_secret])
      write_secret("suunto_subscription_key", @attributes[:subscription_key]) if @provider == "suunto"
      # Optional webhook authentication secret (write-only; blank keeps the stored
      # value). Skipped when pinned via ENV.
      write_secret("#{@provider}_webhook_token", @attributes[:webhook_token]) unless AppConfig.webhook_token_env_pinned?(@provider)

      @setting.save!
      Success(@setting)
    rescue ActiveRecord::RecordInvalid
      Failure(@setting.errors)
    end

    private

    def write_secret(field, value)
      @setting.public_send("#{field}=", value) if value.present?
    end
  end
end
