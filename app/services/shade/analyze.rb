module Shade
  # Orchestrates shade analysis for an activity and persists a ShadeAnalysis.
  # Always returns a Dry::Monads Result; expected conditions (disabled, no
  # timestamps, API errors) are Failures, not exceptions.
  #
  #   Shade::Analyze.call(activity) #=> Success(shade_analysis) | Failure(reason)
  class Analyze < ApplicationService
    def initialize(activity, client: nil)
      @activity = activity
      @client = client
    end

    def call
      return skip(:disabled) unless @client || Shade.enabled?
      return skip(:no_gpx) unless @activity.gpx_file.attached?

      gpx = @activity.gpx_file.download
      # Namespace-tolerant check for per-point timestamps (the API needs them).
      # Metadata-only <time> still slips through here but the API's 422 is caught.
      return skip(:missing_timestamps) unless gpx.match?(/<(?:[\w-]+:)?time>/)

      payload = (@client || Shade.client).render(gpx, filename: filename)
      Success(persist(payload))
    rescue Shade::Client::RateLimitedError, Shade::Client::ServerError, Shade::Client::TimeoutError
      # Transient upstream problems — let them propagate so ShadeAnalysisJob can
      # back off and retry. The analysis row is left untouched (still pending), so
      # the activity page keeps showing "analyzing" until a retry resolves it.
      raise
    rescue Shade::Client::UnprocessableError => e
      failure(:unprocessable, e.message)
    rescue Shade::Client::AuthError => e
      failure(:auth, e.message)
    rescue Shade::Client::Error => e
      failure(:api_error, e.message)
    end

    private

    def persist(payload)
      summary = payload["summary"] || {}
      counts = summary["counts"] || {}
      total = summary["point_count"].to_i
      shaded = %w[shaded tree night].sum { |k| counts[k].to_i }

      shade_analysis.update!(
        status: :processed,
        point_count: total,
        counts: counts,
        distance_meters: summary["distance_m"],
        dem_source: summary["dem_source"],
        canopy_source: summary["canopy_source"],
        schema_version: payload["schema_version"],
        route_geojson: payload["route_geojson"],
        elevation_profile: payload["elevation"] || payload["elevation_profile"],
        warnings: Array(summary["warnings"]),
        recorded_start: summary["recorded_start"],
        recorded_end: summary["recorded_end"],
        shade_percent: total.zero? ? nil : (shaded * 100.0 / total).round(1),
        sun_percent: total.zero? ? nil : (counts["sun"].to_i * 100.0 / total).round(1),
        error_message: nil
      )
      # Persist the terrain horizon grid (gzipped) for the animated shadow
      # overlay. Best effort — the analysis is still useful without it.
      store_shadow_grid(payload["shadow_grid"])

      # Derive time-weighted sun/shade exposure from the route + stream. Best
      # effort: if the stream isn't available the analysis still succeeds, just
      # without second totals.
      Shade::RecordExposure.call(@activity)
      shade_analysis
    end

    # Stores shady.run's `shadow_grid` (terrain horizons) as a gzipped JSON
    # attachment so the browser can animate the terrain shadow across the day.
    def store_shadow_grid(grid)
      return if grid.blank?

      gz = ActiveSupport::Gzip.compress(JSON.generate(grid))
      shade_analysis.shadow_grid.attach(
        io: StringIO.new(gz),
        filename: "shadow_grid_#{@activity.id}.json.gz",
        content_type: "application/json",
        identify: false
      )
    end

    def skip(reason)
      shade_analysis.update!(status: :skipped, error_message: reason.to_s)
      Failure(reason)
    end

    def failure(reason, message)
      shade_analysis.update!(status: :failed, error_message: message)
      Failure([ reason, message ])
    end

    def shade_analysis
      @shade_analysis ||= @activity.shade_analysis || @activity.build_shade_analysis
    end

    def filename
      @activity.gpx_file.filename.to_s.presence || "activity-#{@activity.id}.gpx"
    end
  end
end
