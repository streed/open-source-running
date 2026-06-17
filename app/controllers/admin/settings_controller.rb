module Admin
  # Edit the instance settings the setup wizard set at first run — branding,
  # access policy, email confirmation — for the life of the instance. Writes go
  # through the same Settings::Apply service the wizard uses, so ENV-pinned values
  # stay read-only and are never clobbered.
  class SettingsController < BaseController
    # Gated by require_admin; edits the singleton Setting, not a user record (audit D-1).
    before_action :skip_authorization

    def edit
      @setting = settings_row
    end

    def update
      @setting = settings_row

      case Settings::Apply.call(setting: @setting, attributes: settings_params, access_mode: params[:access_mode])
      in Dry::Monads::Result::Success(_)
        audit!("settings.update", access_mode: params[:access_mode])
        redirect_to edit_admin_settings_path, notice: "Settings saved."
      in Dry::Monads::Result::Failure(_)
        flash.now[:alert] = "Could not save settings."
        render :edit, status: :unprocessable_content
      end
    end

    private

    def settings_row
      Setting.instance || Setting.new(singleton_guard: true)
    end

    def settings_params
      params.fetch(:setting, {}).permit(:app_name, :app_tagline, :require_email_confirmation)
    end
  end
end
