class ProfilesController < ApplicationController
  # Always operates on current_user's own profile — there is no other user's
  # record to reach, so authorization is satisfied explicitly (audit D-1).
  before_action :skip_authorization

  def edit
    @user = current_user
  end

  def update
    @user = current_user

    if @user.update(profile_params)
      redirect_to edit_profile_path, notice: "Profile saved."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private

  def profile_params
    params.require(:user).permit(
      :name, :unit_preference, :time_zone, :weight_kg,
      :max_heart_rate, :resting_heart_rate, :threshold_pace_seconds,
      :mask_shared_routes, :privacy_zone_radius_meters
    )
  end
end
