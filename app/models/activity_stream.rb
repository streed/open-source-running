class ActivityStream < ApplicationRecord
  # `touch: true` keeps the parent's updated_at in step with stream rewrites, so
  # caches keyed on activities.updated_at (e.g. Routes::Heatmap) invalidate even
  # when only the stream changes.
  belongs_to :activity, touch: true

  # `data` is a Hash of parallel arrays keyed by stream name. Each array is
  # aligned by index. Possible keys:
  #   "time_s", "distance_m", "lat", "lng", "elevation_m",
  #   "heart_rate", "cadence", "pace_s_per_km", "grade_pct"
  SERIES_KEYS = %w[
    time_s distance_m lat lng elevation_m heart_rate cadence pace_s_per_km grade_pct
  ].freeze

  def series(key)
    data[key.to_s] || []
  end

  def coordinates
    series(:lat).zip(series(:lng)).reject { |lat, lng| lat.nil? || lng.nil? }
  end

  # GeoJSON LineString (lng, lat order per the spec) for map rendering when no
  # shade overlay is available.
  def line_geojson
    feature(coordinates)
  end

  # Same, but with the start/end trimmed for shared/public views. Returns nil
  # when masking leaves too little route to draw.
  def masked_line_geojson(radius_meters)
    masked = Privacy::RouteMask.call(coordinates, radius_meters: radius_meters)
    masked.size < 2 ? nil : feature(masked)
  end

  # GeoJSON for the start/end portions a shared link would hide at this radius,
  # so the owner can preview on their own map what viewers won't see. A single
  # MultiLineString feature flagged `hidden`; nil when nothing is hidden.
  def hidden_segments_geojson(radius_meters)
    split = Privacy::RouteMask.split(coordinates, radius_meters: radius_meters)
    segments = [ split.hidden_start, split.hidden_end ].select { |seg| seg.size >= 2 }
    return nil if segments.empty?

    {
      "type" => "Feature",
      "geometry" => {
        "type" => "MultiLineString",
        "coordinates" => segments.map { |seg| seg.map { |lat, lng| [ lng, lat ] } }
      },
      "properties" => { "hidden" => true }
    }
  end

  # Distance (metres) hidden at the start and end of the route at this mask
  # radius, so per-distance data (e.g. splits) overlapping the masked region can
  # be trimmed on public views. [0, 0] when masking is off or the track is too
  # short to mask.
  def masked_distance_bounds(radius_meters)
    split = Privacy::RouteMask.split(coordinates, radius_meters: radius_meters)
    [ path_length(split.hidden_start), path_length(split.hidden_end) ]
  end

  private

  def path_length(coords)
    coords.each_cons(2).sum do |(a_lat, a_lng), (b_lat, b_lng)|
      Metrics::Formulas.haversine_distance(a_lat, a_lng, b_lat, b_lng)
    end
  end

  def feature(coords)
    {
      "type" => "Feature",
      "geometry" => {
        "type" => "LineString",
        "coordinates" => coords.map { |lat, lng| [ lng, lat ] }
      },
      "properties" => {}
    }
  end
end
