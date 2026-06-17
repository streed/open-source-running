module Activities
  # Parses an activity's attached GPX, computes type-aware metrics, and persists
  # the summary onto the Activity plus the per-point series onto its
  # ActivityStream. Returns Success(activity) | Failure(reason).
  class ImportGpx < ApplicationService
    def initialize(activity)
      @activity = activity
    end

    def call
      return Failure(:no_gpx_attached) unless @activity.gpx_file.attached?

      track = unwrap(Gpx::Parser.call(@activity.gpx_file.download, filename: filename)) { |r| return r }
      type = ActivityType.normalize(@activity.activity_type.presence || track.activity_type)
      result = unwrap(
        Metrics::Calculator.call(
          track,
          activity_type: type,
          weight_kg: @activity.user.weight_kg,
          max_heart_rate: @activity.user.max_heart_rate,
          resting_heart_rate: @activity.user.resting_heart_rate
        )
      ) { |r| return r }

      persist!(track, type, result)
      Success(@activity)
    end

    private

    def unwrap(result)
      case result
      in Dry::Monads::Result::Success(value) then value
      in Dry::Monads::Result::Failure(reason) then yield Failure(reason)
      end
    end

    def persist!(track, type, result)
      @activity.transaction do
        @activity.update!(
          title: @activity.title.presence || track.name,
          activity_type: type,
          started_at: result.started_at,
          time_zone: @activity.time_zone.presence || @activity.user.time_zone,
          distance_meters: result.distance_meters,
          elapsed_time_seconds: result.elapsed_time_seconds,
          moving_time_seconds: result.moving_time_seconds,
          elevation_gain_meters: result.elevation_gain_meters,
          elevation_loss_meters: result.elevation_loss_meters,
          min_elevation_meters: result.min_elevation_meters,
          max_elevation_meters: result.max_elevation_meters,
          average_speed_mps: result.average_speed_mps,
          max_speed_mps: result.max_speed_mps,
          average_grade: result.average_grade,
          gap_seconds_per_km: result.gap_seconds_per_km,
          vam_meters_per_hour: result.vam_meters_per_hour,
          average_heart_rate: result.average_heart_rate,
          max_heart_rate: result.max_heart_rate,
          average_cadence: result.average_cadence,
          calories: result.calories,
          calorie_model: result.calorie_model,
          relative_effort: result.relative_effort,
          hr_zone_seconds: result.hr_zone_seconds || [],
          bounds: result.bounds,
          splits: result.splits,
          status: :processed,
          processing_error: nil
        )
        stream = @activity.activity_stream || @activity.build_activity_stream
        stream.update!(data: result.streams, point_count: result.point_count)

        store_best_efforts!(track, type)
      end
    end

    # Recompute and persist the activity's best efforts (foot sports only).
    def store_best_efforts!(track, type)
      profile = ActivityType.for(type)
      return unless profile.foot?

      @activity.best_efforts.delete_all
      Metrics::BestEfforts.new(track.points, max_speed: profile.max_speed_mps).call.each do |effort|
        @activity.best_efforts.create!(
          user: @activity.user,
          distance_meters: effort["distance_meters"],
          distance_name: effort["distance_name"],
          elapsed_time_seconds: effort["elapsed_time_seconds"],
          started_at: @activity.started_at
        )
      end
    end

    def filename
      @activity.gpx_file.filename.to_s
    end
  end
end
