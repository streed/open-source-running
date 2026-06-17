class ParseActivityJob < ApplicationJob
  queue_as :default

  def perform(activity_id)
    activity = Activity.find_by(id: activity_id)
    return unless activity

    activity.processing!

    case Activities::ImportGpx.call(activity)
    in Dry::Monads::Result::Success
      enqueue_shade_analysis(activity)
    in Dry::Monads::Result::Failure(reason)
      activity.update(status: :failed, processing_error: Array(reason).join(": "))
    end
  rescue StandardError => e
    # Never strand an activity in "processing" if something unexpected raises.
    activity&.update(status: :failed, processing_error: e.message)
    raise
  end

  private

  # (Re-)analyze shadows. Ensure a pending analysis row exists — created here on
  # the first run, reset here on a reprocess — then queue the run. The pending row
  # is what tells the activity page a fresh run is in flight, so it keeps polling
  # (and withholds the now-stale result) until the run lands, and never polls for
  # an activity that has no run coming.
  def enqueue_shade_analysis(activity)
    return unless Shade.enabled?

    (activity.shade_analysis || activity.build_shade_analysis).pending!
    ShadeAnalysisJob.perform_later(activity.id)
  end
end
