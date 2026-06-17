class ApplicationController < ActionController::Base
  include Pundit::Authorization

  # Until the first-run wizard has created an admin, force every request to it.
  prepend_before_action :require_setup
  before_action :authenticate_user!
  # New sign-ups must complete onboarding (weight + heart rates) before anything else.
  before_action :require_onboarding
  before_action :configure_permitted_parameters, if: :devise_controller?
  # Render every request (including views) in the signed-in user's time zone.
  around_action :use_time_zone

  # Only allow modern browsers (import maps, CSS nesting, :has, webp, ...).
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  rescue_from Pundit::NotAuthorizedError, with: :user_not_authorized

  # Fail loud, not open: every action must either authorize a record (or
  # explicitly skip_authorization), and every index must policy_scope (or
  # skip_policy_scope). Without this, forgetting an authorize call would silently
  # expose data — the only thing standing between us and an IDOR (audit D-1).
  # Devise's own controllers manage their own access and aren't Pundit-aware, so
  # they're exempt. A single after_action (branching on action_name) avoids the
  # `only:/except:` action-existence check, since not every controller has an
  # `index`. Runs only when the action executes — a before_action redirect
  # (auth/setup) halts the chain first.
  after_action :verify_pundit_checks, unless: :pundit_exempt?

  private

  def verify_pundit_checks
    action_name == "index" ? verify_policy_scoped : verify_authorized
  end

  def pundit_exempt?
    devise_controller?
  end

  # Redirect to the first-run setup wizard until it has been completed. Skipped in
  # SetupController and HealthController so the wizard and health check stay reachable.
  def require_setup
    return if AppConfig.setup_completed?

    redirect_to setup_path
  end

  # Hold new sign-ups on the onboarding step until they've given us the profile
  # data the metrics pipeline needs (weight + heart rates). Skipped for Devise's
  # own controllers so sign-in/out, password resets and account management stay
  # reachable (and a half-onboarded user can still sign out), and a no-op when
  # nobody is signed in. OnboardingController itself skips this to avoid a loop;
  # SetupController and HealthController skip it too.
  def require_onboarding
    return if devise_controller?
    return unless current_user
    return if current_user.onboarded?

    redirect_to onboarding_path
  end

  def configure_permitted_parameters
    devise_parameter_sanitizer.permit(:sign_up, keys: [ :name ])
    devise_parameter_sanitizer.permit(:account_update, keys: [ :name ])
  end

  # Datetimes are stored in UTC; this makes dates and clock times *display* in the
  # signed-in user's chosen zone (dashboard period boundaries, joined dates, etc.).
  # Signed-out and public requests fall back to the app default (UTC) — there,
  # activity times come from the activity's own zone via Activity#started_at_local.
  #
  # The zone is resolved (not passed raw) so an unrecognized stored value falls
  # back to the default instead of raising — Time.use_zone(name) blows up on a bad
  # name, and that would brick every page. User validation should prevent a bad
  # value, but this keeps a stray one from taking the whole account down.
  def use_time_zone(&block)
    zone = ActiveSupport::TimeZone[current_user.time_zone.to_s] if current_user
    Time.use_zone(zone, &block)
  end

  def user_not_authorized
    redirect_back fallback_location: root_path, alert: "You are not allowed to do that."
  end
end
