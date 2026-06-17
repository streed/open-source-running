class ParseActivityJob < ApplicationJob
  queue_as :default

  def perform(activity_id)
    activity = Activity.find_by(id: activity_id)
    return unless activity

    activity.processing!

    case Activities::ImportGpx.call(activity)
    in Dry::Monads::Result::Success
      ShadeAnalysisJob.perform_later(activity.id) if Shade.enabled?
    in Dry::Monads::Result::Failure(reason)
      activity.update(status: :failed, processing_error: Array(reason).join(": "))
    end
  rescue StandardError => e
    # Never strand an activity in "processing" if something unexpected raises.
    activity&.update(status: :failed, processing_error: e.message)
    raise
  end
end
