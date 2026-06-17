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

  # Shared styling for text inputs/selects — the themed `.field` component.
  def field_classes(extra = "")
    "field #{extra}".strip
  end

  def nav_link_to(name, path)
    options = { class: "nav-link" }
    options["aria-current"] = "page" if current_page?(path)
    link_to name, path, options
  end

  def flash_classes(level)
    {
      "notice" => "bg-emerald-50 text-emerald-800 border-emerald-200 dark:bg-emerald-500/10 dark:text-emerald-300 dark:border-emerald-500/30",
      "alert" => "bg-rose-50 text-rose-800 border-rose-200 dark:bg-rose-500/10 dark:text-rose-300 dark:border-rose-500/30",
      "error" => "bg-rose-50 text-rose-800 border-rose-200 dark:bg-rose-500/10 dark:text-rose-300 dark:border-rose-500/30"
    }[level.to_s] || "bg-stone-100 text-stone-700 border-stone-200 dark:bg-white/5 dark:text-slate-300 dark:border-white/10"
  end
end
