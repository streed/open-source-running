module Settings
  # Writes the operator-tweakable instance settings onto the singleton Setting
  # row, honouring AppConfig's precedence rule: anything pinned via ENV is
  # env_locked? and must never be overwritten from the UI. Shared by the
  # first-run setup wizard and the admin settings page so both apply identical
  # rules. Returns Success(setting) / Failure(errors).
  class Apply < ApplicationService
    # Access mode collapses the (multi_user, registration_enabled) pair into the
    # three choices an operator actually makes.
    ACCESS_MODES = {
      "solo" => { multi_user: false, registration_enabled: true },
      "open" => { multi_user: true, registration_enabled: true },
      "closed" => { multi_user: true, registration_enabled: false }
    }.freeze

    def initialize(setting:, attributes:, access_mode: nil)
      @setting = setting
      @attributes = attributes
      @access_mode = access_mode
    end

    def call
      @setting.singleton_guard = true
      apply_branding!
      apply_access_mode!
      apply_email_confirmation!
      @setting.save!
      Success(@setting)
    rescue ActiveRecord::RecordInvalid
      Failure(@setting.errors)
    end

    private

    def apply_branding!
      @setting.app_name = @attributes[:app_name].presence unless AppConfig.env_locked?(:app_name)
      @setting.app_tagline = @attributes[:app_tagline].presence unless AppConfig.env_locked?(:app_tagline)
    end

    def apply_access_mode!
      mode = ACCESS_MODES[@access_mode]
      return unless mode

      @setting.multi_user = mode[:multi_user] unless AppConfig.env_locked?(:multi_user)
      @setting.registration_enabled = mode[:registration_enabled] unless AppConfig.env_locked?(:registration_enabled)
    end

    def apply_email_confirmation!
      # Can't require a confirmation we have no way to send, and never override an
      # ENV-pinned value.
      return unless AppConfig.email_enabled?
      return if AppConfig.env_locked?(:require_email_confirmation)

      @setting.require_email_confirmation =
        ActiveModel::Type::Boolean.new.cast(@attributes[:require_email_confirmation])
    end
  end
end
