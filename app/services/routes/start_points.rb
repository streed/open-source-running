module Routes
  # Collects the START coordinate of every processed activity for a user, so the
  # map page can drop one clickable pin per activity (each pin links back to its
  # activity). Only the first GPS point of each track is needed, so — unlike the
  # full-route heatmap — we extract it straight out of the jsonb in Postgres
  # (`data #>> '{lat,0}'` is the first element of the lat/lng series) and never
  # deserialize the multi-thousand-point streams at all.
  #
  # Newest activities are kept first, and the set is capped so the payload stays
  # bounded no matter how many activities pile up; if the cap truncates, it's the
  # oldest history that drops off.
  #
  # NOTE: start points are returned UNMASKED — they are the true start of each
  # track (often home/work). This is correct for the owner's own authenticated
  # view, the same trust tier as the activity page and the heatmap. A start-point
  # map MUST NOT be exposed on any public/shared/unauthenticated surface without
  # first masking each coordinate through Privacy::RouteMask (as
  # SharedActivitiesController does) — do not feed this result to such a surface.
  class StartPoints < ApplicationService
    # Hard ceiling on the number of pins. Each marker is tiny (one coordinate
    # plus a title), but thousands of live Leaflet markers still cost render
    # time, so we keep the newest and flag truncation past this.
    MAX_MARKERS = 2_000

    # A single map pin: where it sits, what it's called, and the param the view
    # layer uses to build its activity link (`activity_path`).
    Marker = Data.define(:param, :title, :lat, :lng)

    Result = Data.define(:markers, :bounds, :truncated) do
      def any? = markers.any?
      def count = markers.size
    end

    def initialize(user)
      @user = user
    end

    def call
      Success(Rails.cache.fetch(cache_key) { build })
    end

    private

    def build
      markers = []
      truncated = false
      min_lat = min_lng = Float::INFINITY
      max_lat = max_lng = -Float::INFINITY

      candidates.each do |activity|
        lat = activity.start_lat
        lng = activity.start_lng
        next if lat.nil? || lng.nil? # treadmill / manual entries carry no GPS start

        # Stop *after* skipping starts-less activities, so the flag only trips
        # when a genuine pin is dropped — the query fetches one row past the cap
        # as a truncation sentinel, and that row may well be a skippable one.
        if markers.size >= MAX_MARKERS
          truncated = true
          break
        end

        lat = lat.to_f
        lng = lng.to_f
        min_lat = lat if lat < min_lat
        max_lat = lat if lat > max_lat
        min_lng = lng if lng < min_lng
        max_lng = lng if lng > max_lng

        markers << Marker.new(param: activity.to_param, title: activity.display_title, lat:, lng:)
      end

      bounds = markers.empty? ? nil : [ [ min_lat, min_lng ], [ max_lat, max_lng ] ]
      Result.new(markers:, bounds:, truncated:)
    end

    # Each processed activity that has a stream, newest first, with its first GPS
    # point pulled straight out of the jsonb so we never load the whole stream.
    # Only the columns display_title / to_param need are selected. One row past
    # the cap acts as the truncation sentinel.
    def candidates
      @user.activities.processed_only.recent
           .joins(:activity_stream)
           .select(
             "activities.public_id",
             "activities.title",
             "activities.activity_type",
             "activities.started_at",
             "activities.time_zone",
             "(activity_streams.data #>> '{lat,0}')::float AS start_lat",
             "(activity_streams.data #>> '{lng,0}')::float AS start_lng"
           )
           .limit(MAX_MARKERS + 1)
    end

    # Invalidates whenever the user's processed set changes (add / delete /
    # reprocess all move the count or the latest updated_at; renaming an activity
    # bumps updated_at too, so pin titles stay fresh; ActivityStream touches its
    # activity, so a stream rewrite bumps it as well). Sub-second precision avoids
    # a same-second delete+add collision. The cap is folded in so tuning it busts
    # stale payloads.
    def cache_key
      count, latest = @user.activities.processed_only
                           .pick(Arel.sql("COUNT(*)"), Arel.sql("MAX(updated_at)"))
      [ "routes/start_points", "v1", @user.id, count.to_i, latest&.to_f, MAX_MARKERS ]
    end
  end
end
