# Map tile configuration. Defaults to the public OpenStreetMap tile server;
# self-hosters with traffic should point MAP_TILE_URL at their own tile server
# or a provider, and set the matching attribution.
Rails.application.config.x.map = ActiveSupport::OrderedOptions.new.tap do |m|
  m.tile_url = ENV.fetch("MAP_TILE_URL", "https://tile.openstreetmap.org/{z}/{x}/{y}.png")
  m.attribution = ENV.fetch("MAP_TILE_ATTRIBUTION", "© OpenStreetMap contributors")
  m.max_zoom = Integer(ENV.fetch("MAP_MAX_ZOOM", "19"))
end
