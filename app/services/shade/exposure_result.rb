module Shade
  # Time-weighted sun/shade exposure for one activity, returned by Shade::Exposure.
  #
  # `seconds_by_class` is elapsed seconds spent under each shady.run
  # classification (zero-filled for every class, so the shape is stable).
  # `class_by_index` is the classification at each ActivityStream point, in stream
  # order — the array the map animation walks to color the moving marker and the
  # trail behind it.
  ExposureResult = Data.define(:seconds_by_class, :class_by_index) do
    # "sun" is direct sun; shaded/tree/night are out-of-sun and grouped as shade,
    # mirroring ShadeAnalysis#shade_percent. "unknown" counts as neither.
    SHADE_CLASSES = %w[shaded tree night].freeze

    def sun_seconds = seconds_for("sun")
    def shade_seconds = SHADE_CLASSES.sum { |c| seconds_for(c) }
    def total_seconds = seconds_by_class.values.sum
    def seconds_for(classification) = seconds_by_class.fetch(classification.to_s, 0.0)

    def sun_percent = percent(sun_seconds)
    def shade_percent = percent(shade_seconds)

    private

    def percent(seconds)
      total_seconds.zero? ? nil : (seconds * 100.0 / total_seconds).round(1)
    end
  end
end
