module Routes
  # Aggregates every processed activity's GPS track for a user into a single
  # additive route heatmap. Each route is downsampled for an at-a-glance
  # city/region view (the full per-activity resolution lives on the activity
  # page), and the whole set is capped so the payload stays bounded no matter
  # how many activities pile up. Newest activities are kept first, so if the cap
  # truncates it's the oldest history that drops off.
  #
  # The result carries plain [lat, lng] line arrays (Leaflet order) rather than
  # GeoJSON: the heatmap renderer draws each route as its own canvas path so
  # overlapping activities composite into brighter, "hotter" lines.
  #
  # NOTE: routes are returned UNMASKED (full tracks, start/end included). This is
  # correct for the owner's own authenticated view, the same trust tier as the
  # activity page. Any future public/shared/embedded heatmap MUST first run each
  # activity's coordinates through Privacy::RouteMask (as SharedActivitiesController
  # does) to hide home/work — do not feed this result to an unauthenticated surface.
  class Heatmap < ApplicationService
    # Per-route sample cap — enough to trace roads at metro zoom without
    # shipping the full 2000-point stream for hundreds of activities.
    MAX_POINTS_PER_ROUTE = 400
    # Hard ceilings on the aggregate payload.
    MAX_ROUTES = 1_000
    MAX_TOTAL_POINTS = 200_000

    Result = Data.define(:routes, :bounds, :activity_count, :point_count, :truncated) do
      def any? = routes.any?
    end

    def initialize(user)
      @user = user
    end

    def call
      Success(Rails.cache.fetch(cache_key) { build })
    end

    private

    def build
      routes = []
      point_count = 0
      truncated = false
      min_lat = min_lng = Float::INFINITY
      max_lat = max_lng = -Float::INFINITY

      candidate_tracks.each do |lat_json, lng_json|
        coords = downsample(coordinates(lat_json, lng_json))
        next if coords.size < 2 # treadmill / manual entries carry no usable track

        # Stop *after* skipping unusable tracks, so the flag only trips when a
        # genuine route is dropped — the query fetches one row past the cap as a
        # truncation sentinel, and that row may well be a skippable one.
        if routes.size >= MAX_ROUTES || point_count + coords.size > MAX_TOTAL_POINTS
          truncated = true
          break
        end

        coords.each do |lat, lng|
          min_lat = lat if lat < min_lat
          max_lat = lat if lat > max_lat
          min_lng = lng if lng < min_lng
          max_lng = lng if lng > max_lng
        end

        routes << coords
        point_count += coords.size
      end

      bounds = routes.empty? ? nil : [ [ min_lat, min_lng ], [ max_lat, max_lng ] ]
      Result.new(routes:, bounds:, activity_count: routes.size, point_count:, truncated:)
    end

    # Just the lat/lng arrays for each candidate stream, newest first, with one
    # row past the cap as a truncation sentinel. We pull only these two series
    # straight out of the jsonb (cast to text so the values parse
    # deterministically) instead of loading the whole ActivityStream — the other
    # seven series and the un-sampled resolution would be deserialized only to be
    # thrown away.
    def candidate_tracks
      ActivityStream
        .joins(:activity)
        .merge(@user.activities.processed_only)
        .order(Arel.sql("activities.started_at DESC NULLS LAST"), Arel.sql("activities.created_at DESC"))
        .limit(MAX_ROUTES + 1)
        .pluck(Arel.sql("(activity_streams.data -> 'lat')::text"), Arel.sql("(activity_streams.data -> 'lng')::text"))
    end

    # Zips the parallel lat/lng JSON arrays into [lat, lng] pairs, dropping any
    # gap where either side is missing (mirrors ActivityStream#coordinates).
    def coordinates(lat_json, lng_json)
      lats = lat_json ? JSON.parse(lat_json) : []
      lngs = lng_json ? JSON.parse(lng_json) : []
      lats.zip(lngs).reject { |lat, lng| lat.nil? || lng.nil? }
    end

    # Even-stride downsample that always keeps the final point so route ends
    # don't drift. Mirrors Metrics::Calculator#downsample_indices.
    def downsample(coords)
      return coords if coords.size <= MAX_POINTS_PER_ROUTE

      step = coords.size.to_f / MAX_POINTS_PER_ROUTE
      sampled = Array.new(MAX_POINTS_PER_ROUTE) { |k| coords[(k * step).floor] }
      sampled[-1] = coords[-1]
      sampled
    end

    # Invalidates whenever the user's processed set changes (add / delete /
    # reprocess all move the count or the latest updated_at; ActivityStream
    # touches its activity, so a stream rewrite bumps it too). Sub-second
    # precision avoids a same-second delete+add collision. Caps are folded in so
    # tuning them busts stale payloads.
    def cache_key
      count, latest = @user.activities.processed_only
                           .pick(Arel.sql("COUNT(*)"), Arel.sql("MAX(updated_at)"))
      [ "routes/heatmap", "v1", @user.id, count.to_i, latest&.to_f,
        MAX_POINTS_PER_ROUTE, MAX_ROUTES, MAX_TOTAL_POINTS ]
    end
  end
end
