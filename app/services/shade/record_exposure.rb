module Shade
  # Computes time-weighted exposure for an activity and stores the sun/shade
  # second totals on its ShadeAnalysis. A thin persistence wrapper around
  # Shade::Exposure so the analysis pipeline and the backfill task share one path.
  # Returns the computed Shade::ExposureResult, or the underlying Failure when
  # there is nothing to record (no processed analysis, no stream, no geometry).
  #
  #   Shade::RecordExposure.call(activity)
  #     #=> Success(Shade::ExposureResult) | Failure(reason)
  class RecordExposure < ApplicationService
    def initialize(activity)
      @activity = activity
    end

    def call
      result = Shade::Exposure.call(@activity)
      return result if result.failure?

      exposure = result.value!
      @activity.shade_analysis.update!(
        sun_seconds: exposure.sun_seconds,
        shade_seconds: exposure.shade_seconds
      )
      Success(exposure)
    end
  end
end
