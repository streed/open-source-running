FactoryBot.define do
  factory :shade_analysis do
    association :activity
    status { :processed }
    point_count { 3 }
    counts { { "sun" => 2, "shaded" => 1, "tree" => 0, "night" => 0, "unknown" => 0 } }
    distance_meters { 1002.0 }
    shade_percent { 33.3 }
    sun_percent { 66.7 }
    dem_source { "usgs-3dep-10m" }
    canopy_source { "esa_worldcover" }
    schema_version { "1.0" }

    # Attaches a tiny gzipped terrain grid, as Shade::Analyze does — required for
    # the animated shadow overlay (ShadeAnalysis#shadow_overlay_ready?).
    trait :with_grid do
      after(:create) do |analysis|
        grid = { "bounds" => [ -122.002, 45.0, -122.0, 45.002 ], "nx" => 2, "ny" => 2,
                 "n_azimuths" => 4, "horizons" => Array.new(4) { [ 10, 10, 10, 10 ] } }
        analysis.shadow_grid.attach(
          io: StringIO.new(ActiveSupport::Gzip.compress(grid.to_json)),
          filename: "grid.json.gz", content_type: "application/json"
        )
      end
    end

    # Mirrors a real shady.run response: the route split into contiguous
    # single-class LineStrings that chain end-to-start (feature 1 begins where
    # feature 0 ends). Coordinates are [lng, lat] and trace the same path as the
    # :activity_stream factory's points.
    route_geojson do
      {
        "type" => "FeatureCollection",
        "features" => [
          {
            "type" => "Feature",
            "properties" => { "classification" => "sun" },
            "geometry" => { "type" => "LineString", "coordinates" => [ [ -122.0, 45.0 ], [ -122.001, 45.001 ] ] }
          },
          {
            "type" => "Feature",
            "properties" => { "classification" => "shaded" },
            "geometry" => { "type" => "LineString", "coordinates" => [ [ -122.001, 45.001 ], [ -122.002, 45.002 ] ] }
          }
        ]
      }
    end
  end
end
