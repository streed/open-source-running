class DashboardController < ApplicationController
  def show
    # Personal dashboard: every query is scoped to current_user, there's no record
    # to authorize. Declared explicitly so the verify_authorized guard is satisfied
    # intentionally rather than by omission (audit D-1).
    skip_authorization
    @stats = Stats::Summary.new(current_user)
    @recent = current_user.activities.processed_only.recent.includes(:shade_analysis).limit(8)
    @processing = current_user.activities
                              .where(status: %i[pending processing failed])
                              .order(created_at: :desc).limit(5)
  end
end
