class ActivitySharesController < ApplicationController
  before_action :set_activity

  def create
    authorize @activity, :share?
    @activity.share!
    redirect_to @activity, notice: "Share link created — anyone with it can view this activity."
  end

  def destroy
    authorize @activity, :unshare?
    @activity.unshare!
    redirect_to @activity, notice: "Sharing turned off. The old link no longer works."
  end

  private

  def set_activity
    @activity = current_user.activities.find_by!(public_id: params[:activity_id])
  end
end
