module Metrics
  # Maps heart rate to training zones. Uses the %HRmax model by default, and the
  # Karvonen / heart-rate-reserve model when a resting HR is known. Five zones,
  # the de-facto standard (Endurance / Moderate / Tempo / Threshold / Anaerobic).
  class HeartRateZones
    DEFAULT_MAX_HR = 190

    # Lower bound of each zone, as a fraction of max HR (or HR reserve).
    ZONE_FLOORS = [ 0.50, 0.60, 0.70, 0.80, 0.90 ].freeze

    LABELS = [ "Endurance", "Moderate", "Tempo", "Threshold", "Anaerobic" ].freeze
    COLORS = [ "#60a5fa", "#22c55e", "#eab308", "#f97316", "#ef4444" ].freeze

    def initialize(max_hr:, resting_hr: nil)
      @max_hr = (max_hr.to_i.positive? ? max_hr.to_i : DEFAULT_MAX_HR).to_f
      @resting_hr = resting_hr.to_i.positive? ? resting_hr.to_i : nil
    end

    # Zero-based zone index (0..4) for a heart rate, or nil when below the Z1 floor.
    def zone_for(heart_rate)
      return nil if heart_rate.nil?

      ZONE_FLOORS.rindex { |pct| heart_rate >= floor_bpm(pct) }
    end

    # Lower BPM bound for each of the five zones.
    def boundaries
      ZONE_FLOORS.map { |pct| floor_bpm(pct).round }
    end

    def model
      @resting_hr ? "Karvonen (HRR)" : "%HRmax"
    end

    private

    def floor_bpm(pct)
      if @resting_hr
        @resting_hr + (pct * (@max_hr - @resting_hr)) # Karvonen (heart-rate reserve)
      else
        pct * @max_hr
      end
    end
  end
end
