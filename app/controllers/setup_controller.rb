# First-run setup wizard: configures the instance and creates the first admin
# account. Reachable only until setup is complete (see AppConfig.setup_completed?);
# afterwards it redirects away. This is what makes the same image installable both
# locally/at home and on a host with nothing but env vars.
class SetupController < ApplicationController
  skip_before_action :authenticate_user!
  skip_before_action :require_setup, raise: false
  skip_before_action :require_onboarding, raise: false

  before_action :ensure_pending
  # First-run bootstrap before any admin exists — no Pundit context to authorize
  # against (audit D-1).
  before_action :skip_authorization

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
      # The founding admin is a new sign-up too: we deliberately don't stamp
      # onboarded_at here, so the onboarding gate routes them through the
      # weight/HR step before the dashboard, like every other new account. (Only
      # accounts that pre-date the feature were grandfathered, by the migration.)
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

      raise ActiveRecord::Rollback if apply_settings.failure?
      @user.save!
      @setting.update!(setup_completed_at: Time.current)
    end
    @user.persisted? && @setting.persisted? && @setting.setup_completed?
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    # Invalid input, or a concurrent submission already created the first admin.
    false
  end

  # Writes the operator-tweakable settings, leaving anything ENV-pinned to
  # AppConfig (shared with the admin settings page via Settings::Apply).
  def apply_settings
    Settings::Apply.call(setting: @setting, attributes: settings_params, access_mode: params[:access_mode])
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
