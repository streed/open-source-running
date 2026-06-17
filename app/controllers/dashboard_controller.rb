class DashboardController < ApplicationController
  def show
    @stats = Stats::Summary.new(current_user)
    @recent = current_user.activities.processed_only.recent.includes(:shade_analysis).limit(8)
    @processing = current_user.activities
                              .where(status: %i[pending processing failed])
                              .order(created_at: :desc).limit(5)
  end
end
