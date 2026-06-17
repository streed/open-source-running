module ApplicationHelper
  def app_name
    AppConfig.name
  end

  def page_title(title = nil)
    [ title.presence, app_name ].compact.join(" · ")
  end

  # Hash for a div's `data:` option, wiring it to the Leaflet map Stimulus
  # controller (Rails converts the underscores to dashes).
  def map_data_attributes(geojson, fallback_color: "#2563eb", hidden_geojson: nil)
    map = Rails.application.config.x.map
    attrs = {
      controller: "map",
      map_tile_url_value: map.tile_url,
      map_attribution_value: map.attribution,
      map_max_zoom_value: map.max_zoom,
      map_fallback_color_value: fallback_color,
      map_geojson_value: geojson.to_json
    }
    # Start/end portions a shared link hides, drawn as a distinct overlay so the
    # owner can preview what viewers won't see.
    attrs[:map_hidden_geojson_value] = hidden_geojson.to_json if hidden_geojson
    attrs
  end

  # Hash for the animated terrain-shadow overlay map div's `data:` option, wiring
  # it to the `shade-overlay` Stimulus controller. The route line is embedded
  # (small); the heavy terrain grid is fetched from `shadow_grid_activity_path`.
  # `day_start_ms` is the route date's local midnight as a UTC epoch (ms) and
  # `start_minute` is the run's start minute-of-day, so the day scrubber opens at
  # the time the activity actually happened.
  def shade_overlay_data_attributes(activity, geojson, stream: nil, hidden_geojson: nil)
    map = Rails.application.config.x.map
    zone = ActiveSupport::TimeZone[activity.time_zone.to_s.presence] || Time.zone
    local = (activity.started_at || Time.current).in_time_zone(zone)
    attrs = {
      controller: "shade-overlay",
      shade_overlay_tile_url_value: map.tile_url,
      shade_overlay_attribution_value: map.attribution,
      shade_overlay_max_zoom_value: map.max_zoom,
      shade_overlay_geojson_value: geojson.to_json,
      shade_overlay_colors_value: ShadeAnalysis::COLORS.to_json,
      shade_overlay_grid_url_value: shadow_grid_activity_path(activity),
      shade_overlay_coords_value: (stream ? stream.series(:lat).zip(stream.series(:lng)) : []).to_json,
      shade_overlay_time_s_value: (stream ? stream.series(:time_s) : []).to_json,
      shade_overlay_day_start_ms_value: local.beginning_of_day.to_i * 1000,
      shade_overlay_start_minute_value: (local.hour * 60) + local.min,
      shade_overlay_tz_offset_minutes_value: local.utc_offset / 60
    }
    attrs[:shade_overlay_hidden_geojson_value] = hidden_geojson.to_json if hidden_geojson
    attrs
  end

  # Hash for the personal route-heatmap div's `data:` option, wiring it to the
  # `heatmap` Stimulus controller. `routes`/`bounds` are JSON-encoded so Stimulus
  # parses them into Array values.
  def heatmap_data_attributes(heatmap)
    map = Rails.application.config.x.map
    {
      controller: "heatmap",
      heatmap_tile_url_value: map.tile_url,
      heatmap_attribution_value: map.attribution,
      heatmap_max_zoom_value: map.max_zoom,
      heatmap_routes_value: heatmap.routes.to_json,
      heatmap_bounds_value: heatmap.bounds.to_json
    }
  end

  # Hash for the start-point map div's `data:` option, wiring it to the
  # `start-map` Stimulus controller. Each marker carries the activity link its
  # pin opens; `markers`/`bounds` are JSON-encoded so Stimulus parses them into
  # Array values.
  def start_map_data_attributes(start_points)
    map = Rails.application.config.x.map
    markers = start_points.markers.map do |marker|
      { url: activity_path(marker.param), title: marker.title, lat: marker.lat, lng: marker.lng }
    end
    {
      controller: "start-map",
      start_map_tile_url_value: map.tile_url,
      start_map_attribution_value: map.attribution,
      start_map_max_zoom_value: map.max_zoom,
      start_map_markers_value: markers.to_json,
      start_map_bounds_value: start_points.bounds.to_json
    }
  end

  # Shared styling for text inputs/selects — the themed `.field` component.
  def field_classes(extra = "")
    "field #{extra}".strip
  end

  def nav_link_to(name, path)
    options = { class: "nav-link" }
    options["aria-current"] = "page" if current_page?(path)
    link_to name, path, options
  end

  # True while an activity's shadows are still being analyzed — a pending analysis
  # row means ParseActivityJob has queued a run (first upload or a reprocess) that
  # hasn't landed yet. The activity page keeps polling until this clears, so
  # freshly recomputed shadows appear on their own without a manual refresh (shade
  # analysis finishes after parsing, via the metered shade.run API). A missing row
  # means no run is coming, so we don't poll forever.
  def shade_in_flight?(activity)
    return false unless Shade.enabled?

    activity.shade_analysis&.pending? || false
  end

  def flash_classes(level)
    {
      "notice" => "bg-emerald-500/10 text-emerald-300 border-emerald-500/30",
      "alert" => "bg-rose-500/10 text-rose-300 border-rose-500/30",
      "error" => "bg-rose-500/10 text-rose-300 border-rose-500/30"
    }[level.to_s] || "bg-white/5 text-slate-300 border-white/10"
  end
end
