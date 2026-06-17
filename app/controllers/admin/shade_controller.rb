module Admin
  # Configure the optional shady.run shade-analysis integration from the
  # dashboard: turn it on/off and set the API key (stored encrypted). Resolved
  # per request through AppConfig; ENV still wins and renders the form read-only
  # (AppConfig#shade_env_pinned?).
  class ShadeController < BaseController
    before_action :skip_authorization

    def edit
      @setting = settings_row
    end

    def update
      @setting = settings_row

      case Settings::ApplyShade.call(setting: @setting, attributes: shade_params)
      in Dry::Monads::Result::Success(_)
        redirect_to edit_admin_shade_path, notice: "Shade settings saved."
      in Dry::Monads::Result::Failure(_)
        flash.now[:alert] = "Could not save shade settings."
        render :edit, status: :unprocessable_content
      end
    end

    private

    def settings_row
      Setting.instance || Setting.new(singleton_guard: true)
    end

    def shade_params
      params.fetch(:setting, {}).permit(:shade_enabled, :shade_api_key)
    end
  end
end
