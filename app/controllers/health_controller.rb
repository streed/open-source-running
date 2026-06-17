class HealthController < ApplicationController
  skip_before_action :authenticate_user!, raise: false
  skip_before_action :require_setup, raise: false
  skip_before_action :require_onboarding, raise: false

  def show
    skip_authorization # unauthenticated infra probe; nothing to authorize (audit D-1)
    ActiveRecord::Base.connection.execute("SELECT 1")
    REDIS_POOL.with { |r| r.ping }
    render json: { status: "ok", time: Time.current.iso8601 }
  rescue => e
    # Log the detail server-side; never leak DB/Redis host, port, db name, or
    # username to an unauthenticated caller (audit LOW-1).
    Rails.logger.error("[health] dependency check failed: #{e.class}: #{e.message}")
    render json: { status: "error" }, status: 503
  end
end
