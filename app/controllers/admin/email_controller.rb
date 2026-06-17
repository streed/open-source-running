module Admin
  # Configure email delivery (SMTP or Resend) from the dashboard. Stored encrypted
  # in the Setting row and applied at send time; ENV still wins and renders the
  # form read-only (AppConfig#email_env_pinned?).
  class EmailController < BaseController
    # Gated by require_admin; edits the singleton Setting, not a user record (audit D-1).
    before_action :skip_authorization

    def edit
      @setting = settings_row
    end

    def update
      @setting = settings_row

      case Settings::ApplyEmail.call(setting: @setting, attributes: email_params)
      in Dry::Monads::Result::Success(_)
        audit!("email.update", backend: @setting.email_backend, smtp_address: @setting.smtp_address)
        redirect_to edit_admin_email_path, notice: "Email settings saved."
      in Dry::Monads::Result::Failure(_)
        flash.now[:alert] = "Could not save email settings."
        render :edit, status: :unprocessable_content
      end
    end

    private

    def settings_row
      Setting.instance || Setting.new(singleton_guard: true)
    end

    def email_params
      params.fetch(:setting, {}).permit(
        :email_backend, :mail_from, :smtp_address, :smtp_port, :smtp_user_name,
        :smtp_password, :smtp_domain, :smtp_authentication, :smtp_enable_starttls, :resend_api_key
      )
    end
  end
end
