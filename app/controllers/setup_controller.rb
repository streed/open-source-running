# First-run setup wizard: configures the instance and creates the first admin
# account. Reachable only until setup is complete (see AppConfig.setup_completed?);
# afterwards it redirects away. This is what makes the same image installable both
# locally/at home and on a host with nothing but env vars.
class SetupController < ApplicationController
  skip_before_action :authenticate_user!
  skip_before_action :require_setup, raise: false

  before_action :ensure_pending

  # Access modes map to the (multi_user, registration_enabled) pair.
  ACCESS_MODES = {
    "solo" => { multi_user: false, registration_enabled: true },
    "open" => { multi_user: true, registration_enabled: true },
    "closed" => { multi_user: true, registration_enabled: false }
  }.freeze

  def show
    @setting = Setting.instance || Setting.new
    @user = User.new
  end

  def create
    @setting = Setting.instance || Setting.new
    @user = User.new(user_params)
    @user.admin = true
    # The operator who runs the wizard is confirmed immediately — they have no way
    # to click a confirmation link before they can sign in and finish setup.
    @user.skip_confirmation! if @user.respond_to?(:skip_confirmation!)

    completed = persist!

    if completed
      sign_in(@user)
      redirect_to after_sign_in_path_for(@user),
        notice: "Welcome to #{AppConfig.name}! Your instance is ready."
    else
      render :show, status: :unprocessable_content
    end
  end

  private

  def persist!
    ActiveRecord::Base.transaction do
      # Re-check inside the transaction so two concurrent submissions can't each
      # create a "first" admin.
      raise ActiveRecord::Rollback if AppConfig.setup_completed?

      apply_settings!
      @user.save!
      @setting.update!(setup_completed_at: Time.current)
    end
    @user.persisted? && @setting.persisted? && @setting.setup_completed?
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    # Invalid input, or a concurrent submission already created the first admin.
    false
  end

  # Writes only the fields the operator is allowed to set — anything pinned via
  # ENV is left to AppConfig and never overridden here.
  def apply_settings!
    @setting.singleton_guard = true
    @setting.app_name = settings_params[:app_name].presence unless AppConfig.env_locked?(:app_name)
    @setting.app_tagline = settings_params[:app_tagline].presence unless AppConfig.env_locked?(:app_tagline)

    apply_access_mode!

    if AppConfig.email_enabled? && !AppConfig.env_locked?(:require_email_confirmation)
      @setting.require_email_confirmation =
        ActiveModel::Type::Boolean.new.cast(settings_params[:require_email_confirmation])
    end

    @setting.save!
  end

  def apply_access_mode!
    mode = ACCESS_MODES[params[:access_mode]]
    return unless mode

    @setting.multi_user = mode[:multi_user] unless AppConfig.env_locked?(:multi_user)
    @setting.registration_enabled = mode[:registration_enabled] unless AppConfig.env_locked?(:registration_enabled)
  end

  def ensure_pending
    redirect_to root_path, notice: "Setup is already complete." if AppConfig.setup_completed?
  end

  def user_params
    params.require(:user).permit(:email, :name, :password, :password_confirmation, :time_zone)
  end

  def settings_params
    params.fetch(:setting, {}).permit(:app_name, :app_tagline, :require_email_confirmation)
  end
end
