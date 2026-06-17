module Metrics
  # Finds the fastest elapsed time to cover each benchmark distance anywhere
  # within an activity (Strava-style "Best Efforts"), via a linear two-pointer
  # sweep over the full-resolution cumulative distance/time with boundary
  # interpolation. Foot sports only (distance-based efforts).
  class BestEfforts
    # [meters, label] in ascending order.
    DISTANCES = [
      [ 400, "400 m" ],
      [ 805, "½ mile" ],
      [ 1000, "1 km" ],
      [ 1609, "1 mile" ],
      [ 3219, "2 mile" ],
      [ 5000, "5 km" ],
      [ 10_000, "10 km" ],
      [ 15_000, "15 km" ],
      [ 16_093, "10 mile" ],
      [ 20_000, "20 km" ],
      [ 21_097, "Half Marathon" ],
      [ 30_000, "30 km" ],
      [ 42_195, "Marathon" ],
      [ 50_000, "50 km" ]
    ].freeze

    def initialize(points)
      @points = points.select(&:time)
    end

    # Returns [{ "distance_meters", "distance_name", "elapsed_time_seconds" }, ...].
    def call
      return [] if @points.size < 2

      build_cumulative
      total = @dist.last

      DISTANCES.filter_map do |meters, name|
        next if total < meters

        seconds = fastest_window(meters)
        next if seconds.nil?

        { "distance_meters" => meters, "distance_name" => name, "elapsed_time_seconds" => seconds.round }
      end
    end

    private

    def build_cumulative
      n = @points.size
      @dist = Array.new(n, 0.0)
      @time = Array.new(n, 0.0)
      t0 = @points.first.time
      (1...n).each do |i|
        a = @points[i - 1]
        b = @points[i]
        @dist[i] = @dist[i - 1] + Formulas.haversine_distance(a.lat, a.lng, b.lat, b.lng)
        @time[i] = (b.time - t0).to_f
      end
    end

    # Minimum time over any window covering >= target meters. The start edge is
    # interpolated so the window measures exactly `target`.
    def fastest_window(target)
      best = nil
      i = 0
      (0...@dist.size).each do |j|
        start_distance = @dist[j] - target
        next if start_distance.negative?

        i += 1 while i + 1 < @dist.size && @dist[i + 1] <= start_distance
        segment = @dist[i + 1] - @dist[i]
        fraction = segment.positive? ? ((start_distance - @dist[i]) / segment).clamp(0.0, 1.0) : 0.0
        start_time = @time[i] + (fraction * (@time[i + 1] - @time[i]))
        window = @time[j] - start_time
        best = window if window.positive? && (best.nil? || window < best)
      end
      best
    end
  end
end
