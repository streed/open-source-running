# Post-signup onboarding: a new account must provide the profile data the metrics
# pipeline relies on (weight for calories; max/resting HR for zones and effort)
# before the rest of the app unlocks. ApplicationController#require_onboarding
# redirects here until onboarded_at is stamped.
class OnboardingController < ApplicationController
  # This controller is reached precisely by the users the gate is holding, so it
  # must not re-apply the gate (that would loop back to itself).
  skip_before_action :require_onboarding
  # Only ever operates on current_user's own record — no other user's data is
  # reachable, so authorization is satisfied explicitly (audit D-1).
  before_action :skip_authorization

  def show
    # Already onboarded (e.g. opened this URL directly or hit the back button) —
    # there's nothing to collect, so send them on.
    return redirect_to dashboard_path if current_user.onboarded?

    @user = current_user
  end

  def update
    # Mirror #show: a re-submission from an already-onboarded account (e.g. a
    # replayed request) is a no-op rather than a re-validate / re-stamp.
    return redirect_to dashboard_path if current_user.onboarded?

    @user = current_user
    @user.assign_attributes(onboarding_params.merge(onboarded_at: Time.current))

    if @user.save(context: :onboarding)
      redirect_to dashboard_path, notice: "You're all set — welcome to #{AppConfig.name}!"
    else
      # Nothing was persisted; drop the in-memory stamp so the view never treats
      # the account as onboarded while re-rendering the form with errors.
      @user.onboarded_at = nil
      render :show, status: :unprocessable_content
    end
  end

  private

  def onboarding_params
    params.require(:user).permit(:weight_kg, :max_heart_rate, :resting_heart_rate)
  end
end
