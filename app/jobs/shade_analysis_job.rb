class ShadeAnalysisJob < ApplicationJob
  queue_as :default

  # Retry transient upstream issues; give up on permanent ones (handled as
  # Failures inside the service, which marks the analysis failed/skipped).
  retry_on Shade::Client::RateLimitedError, wait: :polynomially_longer, attempts: 3
  retry_on Shade::Client::ServerError, wait: :polynomially_longer, attempts: 3

  def perform(activity_id)
    activity = Activity.find_by(id: activity_id)
    return unless activity

    Shade::Analyze.call(activity)
  end
end
