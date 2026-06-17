module Admin
  # Admin overview: instance counts, optional-capability status, and a live
  # Sidekiq snapshot.
  class DashboardController < BaseController
    def show
      skip_authorization # gated by require_admin; instance-wide snapshot, no record (audit D-1)
      @snapshot = Admin::Snapshot.new
    end
  end
end
