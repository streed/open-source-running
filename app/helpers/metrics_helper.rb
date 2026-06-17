module MetricsHelper
  MI_PER_M = 1.0 / 1609.344
  FT_PER_M = 3.28084

  def imperial?(user = current_user)
    user&.imperial?
  end

  def format_distance(meters, user = current_user)
    return "—" if meters.to_f <= 0

    if imperial?(user)
      "#{number_with_precision(meters * MI_PER_M, precision: 2)} mi"
    else
      "#{number_with_precision(meters / 1000.0, precision: 2)} km"
    end
  end

  def format_elevation(meters, user = current_user)
    return "—" if meters.nil?

    imperial?(user) ? "#{(meters * FT_PER_M).round} ft" : "#{meters.round} m"
  end

  # Short elevation unit for the current user ("ft" or "m"), for column headers
  # and chart titles that show the unit once alongside bare numbers.
  def elevation_unit(user = current_user)
    imperial?(user) ? "ft" : "m"
  end

  # Elevation as a bare rounded integer in the user's unit (no suffix) — for
  # compact columns like the splits table where the unit is shown in the header.
  def elevation_value(meters, user = current_user)
    return 0 if meters.nil?

    imperial?(user) ? (meters * FT_PER_M).round : meters.round
  end

  # Vertical ascent rate in the user's elevation unit per hour.
  def format_vam(meters_per_hour, user = current_user)
    return "—" if meters_per_hour.nil?

    imperial?(user) ? "#{(meters_per_hour * FT_PER_M).round} ft/h" : "#{meters_per_hour.round} m/h"
  end

  def format_duration(seconds)
    s = seconds.to_i
    return "—" if s <= 0

    hours = s / 3600
    minutes = (s % 3600) / 60
    secs = s % 60
    hours.positive? ? format("%d:%02d:%02d", hours, minutes, secs) : format("%d:%02d", minutes, secs)
  end

  # Pace in mm:ss per km (metric) or per mile (imperial).
  def format_pace(seconds_per_km, user = current_user)
    return "—" if seconds_per_km.nil? || seconds_per_km <= 0

    per_unit = imperial?(user) ? seconds_per_km * 1.609344 : seconds_per_km
    label = imperial?(user) ? "/mi" : "/km"
    total = per_unit.round
    "#{total / 60}:#{format('%02d', total % 60)} #{label}"
  end

  # Pace axis unit for the current user ("/mi" or "/km").
  def pace_unit(user = current_user)
    imperial?(user) ? "/mi" : "/km"
  end

  def format_speed(mps, user = current_user)
    return "—" if mps.to_f <= 0

    if imperial?(user)
      "#{number_with_precision(mps * 2.2369363, precision: 1)} mph"
    else
      "#{number_with_precision(mps * 3.6, precision: 1)} km/h"
    end
  end

  # The headline velocity for an activity: pace for foot sports, speed for wheel.
  def primary_velocity(activity, user = current_user)
    if ActivityType.for(activity.activity_type).speed?
      format_speed(activity.average_speed_mps, user)
    else
      format_pace(activity.average_pace_seconds_per_km, user)
    end
  end

  def primary_velocity_label(activity)
    ActivityType.for(activity.activity_type).speed? ? "Avg speed" : "Avg pace"
  end

  def split_unit_key(user = current_user)
    imperial?(user) ? "mi" : "km"
  end

  def split_unit_label(user = current_user)
    imperial?(user) ? "mi" : "km"
  end

  # mm:ss for a stored split pace (seconds per split unit).
  def format_split_pace(seconds)
    return "—" if seconds.nil? || seconds <= 0

    total = seconds.round
    "#{total / 60}:#{format('%02d', total % 60)}"
  end

  # Per-zone rows for an activity's HR-zone distribution.
  def hr_zone_rows(activity)
    seconds = activity.hr_zone_seconds
    return [] if seconds.blank?

    total = seconds.sum
    Metrics::HeartRateZones::LABELS.each_with_index.map do |label, i|
      secs = seconds[i].to_i
      {
        index: i + 1,
        label: label,
        color: Metrics::HeartRateZones::COLORS[i],
        seconds: secs,
        percent: total.positive? ? (secs * 100.0 / total).round : 0
      }
    end
  end

  def medal_icon(medal)
    { gold: "🥇", silver: "🥈", bronze: "🥉" }[medal]
  end
end
