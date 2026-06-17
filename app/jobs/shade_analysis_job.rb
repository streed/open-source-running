class ShadeAnalysisJob < ApplicationJob
  queue_as :default

  # Transient upstream problems (429, 5xx, timeout) propagate out of
  # Shade::Analyze so we can back off and retry here. The analysis row stays
  # :pending across retries — so the activity page keeps showing "analyzing" —
  # and is marked failed once the attempts are exhausted (the block below), which
  # clears the poll. Permanent problems are handled as Failures inside the service
  # (which marks the analysis failed/skipped) and never reach this retry.
  TRANSIENT_ERRORS = [
    Shade::Client::RateLimitedError,
    Shade::Client::ServerError,
    Shade::Client::TimeoutError
  ].freeze

  retry_on(*TRANSIENT_ERRORS, wait: :polynomially_longer, attempts: 5) do |job, error|
    job.send(:mark_failed, job.arguments.first, error)
  end

  def perform(activity_id)
    activity = Activity.find_by(id: activity_id)
    return unless activity

    Shade::Analyze.call(activity)
  rescue *TRANSIENT_ERRORS
    # Leave the row :pending and re-raise so retry_on (above) handles the backoff;
    # must come before the StandardError rescue so we don't mark it failed here.
    raise
  rescue StandardError => e
    # An unexpected crash (e.g. a storage or DB error, outside the Shade::Client
    # errors Analyze handles) must not strand the analysis at :pending — that
    # would leave the activity page polling for it forever. Mark it failed to
    # clear the poll, then re-raise so the failure still surfaces in Sidekiq.
    mark_failed(activity_id, e)
    raise
  end

  private

  def mark_failed(activity_id, error)
    analysis = Activity.find_by(id: activity_id)&.shade_analysis
    analysis&.update(status: :failed, error_message: error.message.to_s[0, 500])
  end
end
