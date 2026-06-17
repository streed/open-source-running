module Shade
  # Computes time-weighted sun/shade exposure for an activity by joining the
  # shady.run shade segments to the activity's GPS stream.
  #
  # The shade route_geojson is the SAME physical route as the stream, but
  # resampled to a coarser, variable resolution — so the two are NOT index
  # aligned. We join by fraction-of-distance-along-route, which is exact because
  # both axes traverse the identical path start to finish. The output feeds both
  # the per-activity exposure summary and the animated map.
  #
  #   Shade::Exposure.call(activity)
  #     #=> Success(Shade::ExposureResult)
  #      |  Failure(:not_processed | :no_stream | :no_geometry)
  class Exposure < ApplicationService
    def initialize(activity)
      @activity = activity
    end

    def call
      shade = @activity.shade_analysis
      return Failure(:not_processed) unless shade&.processed?

      stream = @activity.activity_stream
      lats  = stream&.series(:lat) || []
      lngs  = stream&.series(:lng) || []
      times = stream&.series(:time_s) || []
      return Failure(:no_stream) if lats.size < 2 || lngs.size != lats.size || times.size != lats.size

      spans = classification_spans(shade.route_geojson)
      return Failure(:no_geometry) if spans.empty?

      class_by_index = classify_points(lats, lngs, spans)
      seconds        = accumulate_seconds(class_by_index, times)

      Success(ExposureResult.new(seconds_by_class: seconds, class_by_index: class_by_index))
    end

    private

    # Spans of [from, to] cumulative distance (m) along the shade route, each
    # tagged with its classification. shady.run returns the route split into
    # contiguous single-class LineStrings that chain end-to-start, so walking
    # every feature's vertex pairs in order yields one continuous distance axis.
    def classification_spans(geojson)
      features = geojson.is_a?(Hash) ? Array(geojson["features"]) : []
      spans = []
      cum = 0.0
      features.each do |feature|
        klass  = feature.dig("properties", "classification")
        coords = feature.dig("geometry", "coordinates") || []
        coords.each_cons(2) do |(lng1, lat1), (lng2, lat2)|
          len = Metrics::Formulas.haversine_distance(lat1, lng1, lat2, lng2)
          next if len.zero?

          spans << { from: cum, to: cum + len, classification: klass }
          cum += len
        end
      end
      spans
    end

    # Classification at each stream point. We map each point's fraction of the
    # stream's total distance onto the shade route's distance axis and read off
    # the covering span. Both axes are monotonic, so a single forward pointer
    # walks them together — O(points + spans).
    def classify_points(lats, lngs, spans)
      cum          = cumulative_distance(lats, lngs)
      stream_total = cum.last
      shade_total  = spans.last[:to]
      scale        = stream_total.zero? ? 0.0 : shade_total / stream_total

      j = 0
      lats.each_index.map do |i|
        d = cum[i] * scale
        j += 1 while j < spans.size - 1 && d > spans[j][:to]
        spans[j][:classification]
      end
    end

    # Elapsed seconds per class. Each inter-point interval's duration is split
    # evenly between the classes at its two endpoints, so a sun/shade boundary
    # doesn't bias the count toward either side. Totals to the elapsed time.
    def accumulate_seconds(class_by_index, times)
      seconds = ShadeAnalysis::CLASSIFICATIONS.index_with { 0.0 }
      (0...times.size - 1).each do |i|
        dt = times[i + 1].to_f - times[i].to_f
        next if dt <= 0

        [ class_by_index[i], class_by_index[i + 1] ].each do |klass|
          key = seconds.key?(klass) ? klass : "unknown"
          seconds[key] += dt / 2.0
        end
      end
      seconds
    end

    def cumulative_distance(lats, lngs)
      cum = [ 0.0 ]
      (1...lats.size).each do |i|
        cum << cum.last + Metrics::Formulas.haversine_distance(lats[i - 1], lngs[i - 1], lats[i], lngs[i])
      end
      cum
    end
  end
end
