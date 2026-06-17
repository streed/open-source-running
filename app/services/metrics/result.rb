module Metrics
  # The computed summary for an activity, returned by Metrics::Calculator and
  # persisted onto the Activity + ActivityStream by Activities::ImportGpx.
  Result = Data.define(
    :distance_meters,
    :elapsed_time_seconds,
    :moving_time_seconds,
    :elevation_gain_meters,
    :elevation_loss_meters,
    :min_elevation_meters,
    :max_elevation_meters,
    :average_speed_mps,
    :max_speed_mps,
    :average_grade,
    :gap_seconds_per_km,
    :vam_meters_per_hour,
    :average_heart_rate,
    :max_heart_rate,
    :average_cadence,
    :calories,
    :calorie_model,
    :hr_zone_seconds,
    :relative_effort,
    :started_at,
    :bounds,
    :splits,
    :streams,
    :point_count
  )
end
