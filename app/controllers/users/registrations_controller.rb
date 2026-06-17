module Users
  # Gates Devise sign-ups behind the instance's registration policy
  # (REGISTRATION_ENABLED / MULTI_USER_MODE).
  class RegistrationsController < Devise::RegistrationsController
    before_action :ensure_registration_open, only: %i[new create]

    private

    def ensure_registration_open
      return if AppConfig.registration_enabled?

      redirect_to new_user_session_path, alert: "Registration is disabled on this instance."
    end
  end
end
