module Settings
  # Writes the shade-analysis toggle + API key onto the singleton Setting from the
  # admin dashboard. The API key is write-only: a blank field leaves the stored
  # value untouched, so saving the form without re-typing the key keeps it. When
  # shade is pinned via ENV the form is read-only, so this is a no-op for safety.
  # Returns Success(setting) / Failure(errors).
  class ApplyShade < ApplicationService
    def initialize(setting:, attributes:)
      @setting = setting
      @attributes = attributes
    end

    def call
      return Success(@setting) if AppConfig.shade_env_pinned?

      @setting.singleton_guard = true
      @setting.shade_enabled = ActiveModel::Type::Boolean.new.cast(@attributes[:shade_enabled])
      @setting.shade_api_key = @attributes[:shade_api_key] if @attributes[:shade_api_key].present?

      @setting.save!
      Success(@setting)
    rescue ActiveRecord::RecordInvalid
      Failure(@setting.errors)
    end
  end
end
