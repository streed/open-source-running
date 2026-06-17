class ApplicationController < ActionController::Base
  include Pundit::Authorization

  # Until the first-run wizard has created an admin, force every request to it.
  prepend_before_action :require_setup
  before_action :authenticate_user!
  before_action :configure_permitted_parameters, if: :devise_controller?

  # Only allow modern browsers (import maps, CSS nesting, :has, webp, ...).
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  rescue_from Pundit::NotAuthorizedError, with: :user_not_authorized

  private

  # Redirect to the first-run setup wizard until it has been completed. Skipped in
  # SetupController and HealthController so the wizard and health check stay reachable.
  def require_setup
    return if AppConfig.setup_completed?

    redirect_to setup_path
  end

  def configure_permitted_parameters
    devise_parameter_sanitizer.permit(:sign_up, keys: [ :name ])
    devise_parameter_sanitizer.permit(:account_update, keys: [ :name ])
  end

  def user_not_authorized
    redirect_back fallback_location: root_path, alert: "You are not allowed to do that."
  end
end
