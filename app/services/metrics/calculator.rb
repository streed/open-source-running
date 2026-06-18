module Metrics
  # Computes activity metrics from a parsed GPX track, tuned per activity type
  # (moving threshold, GPS-noise speed cap, calorie model, GAP applicability,
  # cadence convention). The underlying math lives in Metrics::Formulas.
  #
  #   Metrics::Calculator.call(track, activity_type: "run", weight_kg: 70)
  class Calculator < ApplicationService
    # Smoothing windows are defined in physical units (± metres of ground distance
    # for elevation, ± seconds for speed) rather than a point count, so the same
    # route smooths identically whether recorded at 1 Hz or with sparse "smart
    # recording". See Formulas.windowed_average.
    ELEVATION_SMOOTHING_RADIUS_M = 20.0
    ELEVATION_THRESHOLD_M = 2.5
    SPEED_SMOOTHING_RADIUS_S = 5.0
    GRADE_GATE = 0.02
    ZERO_DT_MAX_GAP_M = 5.0
    MAX_STREAM_POINTS = 2000
    BIKE_MASS_KG = 8.0
    SPLIT_UNITS = { "km" => 1000.0, "mi" => 1609.344 }.freeze

    def initialize(track, activity_type: "run", weight_kg: nil, max_heart_rate: nil, resting_heart_rate: nil)
      @points = track.points
      @type = ActivityType.for(activity_type)
      @weight_kg = weight_kg.to_f.positive? ? weight_kg.to_f : nil
      @zones = HeartRateZones.new(max_hr: max_heart_rate, resting_hr: resting_heart_rate)
    end

    def call
      return Failure(:insufficient_points) if @points.size < 2

      compute
      Success(build_result)
    end

    private

    def compute
      n = @points.size
      @seg_dist = Array.new(n, 0.0)
      @seg_time = Array.new(n, 0.0)
      @seg_speed = Array.new(n, 0.0)
      @grade = Array.new(n, 0.0)
      cap = @type.max_speed_mps

      (1...n).each do |i|
        a = @points[i - 1]
        b = @points[i]
        dist = Formulas.haversine_distance(a.lat, a.lng, b.lat, b.lng)
        dt = a.time && b.time ? (b.time - a.time).to_f : 0.0
        dt = 0.0 if dt.negative?
        speed = dt.positive? ? dist / dt : 0.0

        # Reject GPS spikes: an implausible speed means the fix jumped, so the
        # segment distance is spurious — drop it.
        if cap && dt.positive? && speed > cap
          dist = 0.0
          speed = 0.0
        elsif dt <= 0 && dist > ZERO_DT_MAX_GAP_M
          # No time delta but a large jump → almost certainly a GPS glitch or a
          # merge artifact; don't let it inflate distance, splits, or avg speed.
          dist = 0.0
        end

        @seg_dist[i] = dist
        @seg_time[i] = dt
        @seg_speed[i] = speed
      end

      @cum_dist = Array.new(n, 0.0)
      cum_time = Array.new(n, 0.0)
      (1...n).each do |i|
        @cum_dist[i] = @cum_dist[i - 1] + @seg_dist[i]
        cum_time[i] = cum_time[i - 1] + @seg_time[i]
      end
      @total_distance = @cum_dist.last

      # Smooth elevation over a fixed ground DISTANCE and speed over a fixed TIME
      # span (rate-independent), then differentiate grade from the SAME smoothed
      # elevation the gain/loss totals use. Differentiating raw altitude over the
      # few metres between points turns sub-metre noise into wild grades, and the
      # convex Minetti/GAP/cycling-power models bias calories and grade-adjusted
      # pace systematically high — worse the denser the sampling.
      @smoothed_elev = Formulas.windowed_average(@points.map(&:elevation), @cum_dist, ELEVATION_SMOOTHING_RADIUS_M)
      @smoothed_speed = Formulas.windowed_average(@seg_speed, cum_time, SPEED_SMOOTHING_RADIUS_S)

      (1...n).each do |i|
        e0 = @smoothed_elev[i - 1]
        e1 = @smoothed_elev[i]
        elev_delta = e0 && e1 ? e1 - e0 : 0.0
        @grade[i] = @seg_dist[i].positive? ? elev_delta / @seg_dist[i] : 0.0
      end
    end

    # A segment counts as moving when its SMOOTHED speed (the same ±SPEED_SMOOTHING
    # window the pace stream uses) clears the type's threshold. Thresholding the raw
    # per-segment speed badly undercounts moving time on 1 Hz tracks: GPS position
    # quantisation makes many one-second segments report ~0 m/s followed by a
    # double-speed "catch-up" segment, so a continuously moving runner reads as
    # stopped roughly half the time (a real 2h11m trail run measured 1h20m moving).
    # Smoothing collapses that sub-second jitter back to the true sustained speed,
    # while genuine stops longer than the window still smooth to ~0 and are excluded.
    def moving?(index)
      @smoothed_speed[index] >= @type.moving_threshold_mps
    end

    def moving_seconds
      @moving_seconds ||= (1...@points.size).sum { |i| moving?(i) ? @seg_time[i] : 0.0 }.round
    end

    def elapsed_seconds
      times = @points.filter_map(&:time)
      times.size < 2 ? 0 : (times.last - times.first).round
    end

    def elevation
      @elevation ||= begin
        gain, loss = Formulas.elevation_gain_loss(@smoothed_elev, threshold: ELEVATION_THRESHOLD_M)
        present = @smoothed_elev.compact
        { gain: gain, loss: loss, min: present.min&.round(1), max: present.max&.round(1) }
      end
    end

    def average_speed_mps
      return 0.0 if moving_seconds.zero?

      (@total_distance / moving_seconds).round(3)
    end

    def max_speed_mps
      (@smoothed_speed.max || 0.0).round(3)
    end

    def average_grade
      present = @smoothed_elev.compact
      return nil if @total_distance <= 0 || present.size < 2

      ((present.last - present.first) / @total_distance * 100).round(1)
    end

    def gap_seconds_per_km
      return nil unless @type.applies_gap?
      return nil if moving_seconds.zero? || @total_distance <= 0

      # Pair moving distance with moving time (the numerator), so stopped drift
      # doesn't bias grade-adjusted pace fast.
      flat = (1...@points.size).sum { |i| moving?(i) ? @seg_dist[i] * Formulas.grade_adjustment(@grade[i]) : 0.0 }
      flat <= 0 ? nil : (moving_seconds / (flat / 1000.0)).round
    end

    def vam_meters_per_hour
      ascending = (1...@points.size).sum { |i| @grade[i] > GRADE_GATE && moving?(i) ? @seg_time[i] : 0.0 }
      return nil if ascending <= 0 || elevation[:gain].to_f <= 0

      (elevation[:gain] * 3600.0 / ascending).round
    end

    def heart_rate
      hrs = @points.filter_map(&:heart_rate)
      return { avg: nil, max: nil } if hrs.empty?

      # Time-weight the average so it agrees with the (time-weighted) zone chart
      # and is not biased by uneven sampling (e.g. smart recording, paused GPS).
      # Fall back to a plain point mean when no usable per-segment timing exists.
      weighted = 0.0
      seconds = 0.0
      (1...@points.size).each do |i|
        hr = @points[i].heart_rate
        next unless hr && @seg_time[i].positive?

        weighted += hr * @seg_time[i]
        seconds += @seg_time[i]
      end
      avg = seconds.positive? ? (weighted / seconds).round : (hrs.sum.to_f / hrs.size).round
      { avg: avg, max: hrs.max }
    end

    # Seconds spent in each of the 5 HR zones (nil when the activity has no HR).
    def hr_zone_seconds
      return nil unless @points.any?(&:heart_rate)

      buckets = Array.new(5, 0.0)
      (1...@points.size).each do |i|
        hr = @points[i].heart_rate
        next unless hr && @seg_time[i].positive?

        # Heart rates below the Z1 floor (warm-up drift, sensor dropouts) are not
        # zone-1 effort — exclude them rather than inflating Z1 and TRIMP.
        zone = @zones.zone_for(hr)
        buckets[zone] += @seg_time[i] if zone
      end
      buckets.map(&:round)
    end

    # Relative Effort via Edwards TRIMP: minutes-in-zone weighted by zone number.
    def relative_effort(zone_seconds)
      return nil if zone_seconds.nil?

      zone_seconds.each_with_index.sum { |seconds, i| (seconds / 60.0) * (i + 1) }.round
    end

    # 2 when foot-sport cadence is recorded per-leg (single-leg band), else 1.
    # Applied to BOTH the average and the per-point stream so they agree.
    def cadence_multiplier
      return @cadence_multiplier if defined?(@cadence_multiplier)

      @cadence_multiplier =
        if @type.cadence_kind == :steps
          cads = @points.filter_map(&:cadence).reject(&:zero?)
          avg = cads.empty? ? 0.0 : cads.sum.to_f / cads.size
          avg.positive? && avg < 120 ? 2 : 1
        else
          1
        end
    end

    def average_cadence
      return nil if @type.cadence_kind == :none

      cads = @points.filter_map(&:cadence).reject(&:zero?)
      return nil if cads.empty?

      ((cads.sum.to_f / cads.size) * cadence_multiplier).round
    end

    def calories
      model = @type.calorie_model
      return [ nil, nil ] if model == :none || @weight_kg.nil?

      total = (1...@points.size).sum do |i|
        next 0.0 unless moving?(i)

        seconds = @seg_time[i]
        next 0.0 if seconds <= 0

        segment_kcal(model, i, seconds)
      end
      [ total.round, model.to_s ]
    end

    def segment_kcal(model, i, seconds)
      case model
      when :minetti_run
        Formulas.minetti_segment_kcal(Formulas.minetti_cost(@grade[i]), @weight_kg, @seg_dist[i]) + resting_kcal(seconds)
      when :minetti_walk
        Formulas.minetti_segment_kcal(Formulas.minetti_walk_cost(@grade[i]), @weight_kg, @seg_dist[i]) + resting_kcal(seconds)
      when :cycling
        Formulas.cycling_segment_kcal(@seg_speed[i], @grade[i], @weight_kg + BIKE_MASS_KG, seconds)
      else
        0.0
      end
    end

    def resting_kcal(seconds)
      @weight_kg * (seconds / 3600.0) # ~1 MET baseline for a gross figure
    end

    def bounds
      lats = @points.map(&:lat)
      lngs = @points.map(&:lng)
      { "sw" => [ lats.min, lngs.min ], "ne" => [ lats.max, lngs.max ] }
    end

    def splits
      SPLIT_UNITS.transform_values { |unit_m| build_splits(unit_m) }
    end

    def build_splits(unit_m)
      results = []
      bucket = new_bucket

      (1...@points.size).each do |i|
        time_per_m = @seg_dist[i].positive? ? @seg_time[i] / @seg_dist[i] : 0.0
        grade_adj = Formulas.grade_adjustment(@grade[i])
        remaining = @seg_dist[i]

        while bucket[:dist] + remaining >= unit_m && remaining.positive?
          need = unit_m - bucket[:dist]
          bucket[:dist] += need
          bucket[:time] += need * time_per_m
          bucket[:flat] += need * grade_adj
          results << finalize_split(results.size + 1, bucket, unit_m)
          bucket = new_bucket
          remaining -= need
        end

        bucket[:dist] += remaining
        bucket[:time] += remaining * time_per_m
        bucket[:flat] += remaining * grade_adj
        if (hr = @points[i].heart_rate)
          bucket[:hr_sum] += hr
          bucket[:hr_n] += 1
        end
      end

      results << finalize_split(results.size + 1, bucket, unit_m) if bucket[:dist] > unit_m * 0.05
      apply_split_elevation!(results, unit_m)
      mark_fastest(results, unit_m)
      results
    end

    # Fill in each split's elevation gain/loss with ONE continuous deadband pass
    # over the whole smoothed series — the SAME reference, threshold, and committed
    # increments the activity total uses (Formulas.elevation_gain_loss) — bucketing
    # every committed change into the split that holds the point where it crosses
    # the threshold. Because this is that single pass, only attributed per split,
    # the per-split gains and losses sum EXACTLY to the activity total. Computing
    # each split independently instead reset the reference at every boundary and
    # silently dropped up to ELEVATION_THRESHOLD_M of in-progress climb per split,
    # so the splits summed short of the total.
    def apply_split_elevation!(results, unit_m)
      return if results.empty?

      gains = Array.new(results.size, 0.0)
      losses = Array.new(results.size, 0.0)
      reference = nil

      @smoothed_elev.each_with_index do |elev, i|
        next if elev.nil?

        if reference.nil?
          reference = elev
          next
        end

        delta = elev - reference
        next if delta.abs < ELEVATION_THRESHOLD_M

        split = [ (@cum_dist[i] / unit_m).floor, results.size - 1 ].min
        if delta.positive?
          gains[split] += delta
        else
          losses[split] += -delta
        end
        reference = elev
      end

      results.each_with_index do |split, k|
        split["elevation_gain_m"] = gains[k].round(1)
        split["elevation_loss_m"] = losses[k].round(1)
      end
    end

    # Flag the fastest full-length split so the UI can highlight it.
    def mark_fastest(splits, unit_m)
      fastest = splits.select { |s| s["distance_m"] >= unit_m * 0.97 }.min_by { |s| s["pace_s_per_unit"] }
      fastest["is_fastest"] = true if fastest
    end

    def new_bucket
      { dist: 0.0, time: 0.0, flat: 0.0, hr_sum: 0, hr_n: 0 }
    end

    def finalize_split(index, bucket, unit_m)
      pace = bucket[:dist].positive? ? (bucket[:time] / (bucket[:dist] / unit_m)).round : 0
      gap = bucket[:flat].positive? ? (bucket[:time] / (bucket[:flat] / unit_m)).round : nil
      {
        "index" => index,
        "distance_m" => bucket[:dist].round(1),
        "moving_time_s" => bucket[:time].round,
        "pace_s_per_unit" => pace,
        # elevation_gain_m / elevation_loss_m are filled by apply_split_elevation!,
        # in one continuous deadband pass so the per-split totals reconcile with the
        # activity total rather than each split resetting the reference.
        "elevation_gain_m" => 0.0,
        "elevation_loss_m" => 0.0,
        "avg_heart_rate" => bucket[:hr_n].positive? ? (bucket[:hr_sum].to_f / bucket[:hr_n]).round : nil
      }
    end

    def streams
      idx = downsample_indices(@points.size, MAX_STREAM_POINTS)
      base = @points.find(&:time)&.time
      {
        "time_s" => idx.map { |i| @points[i].time && base ? (@points[i].time - base).round : nil },
        "distance_m" => idx.map { |i| @cum_dist[i].round(1) },
        "lat" => idx.map { |i| @points[i].lat.round(6) },
        "lng" => idx.map { |i| @points[i].lng.round(6) },
        "elevation_m" => idx.map { |i| @smoothed_elev[i]&.round(1) },
        "heart_rate" => idx.map { |i| @points[i].heart_rate },
        "cadence" => idx.map { |i| @points[i].cadence&.*(cadence_multiplier) },
        # Pace only while moving. Gating on moving? (smoothed speed ≥ threshold)
        # rather than merely positive keeps a near-stationary fix — whose smoothed
        # speed can be float residue like 4e-20 — from blowing 1000/speed up into an
        # absurd pace (one stop once produced 2.5e19 s/km); the chart shows a gap.
        "pace_s_per_km" => idx.map { |i| moving?(i) ? (1000.0 / @smoothed_speed[i]).round : nil },
        "grade_pct" => idx.map { |i| (@grade[i] * 100).round(1) }
      }
    end

    def downsample_indices(size, max)
      return (0...size).to_a if size <= max

      step = size.to_f / max
      indices = (0...max).map { |k| (k * step).floor }
      indices << size - 1 unless indices.last == size - 1
      indices
    end

    def build_result
      hr = heart_rate
      cals, model = calories
      zones = hr_zone_seconds
      Result.new(
        distance_meters: @total_distance.round(1),
        elapsed_time_seconds: elapsed_seconds,
        moving_time_seconds: moving_seconds,
        elevation_gain_meters: elevation[:gain],
        elevation_loss_meters: elevation[:loss],
        min_elevation_meters: elevation[:min],
        max_elevation_meters: elevation[:max],
        average_speed_mps: average_speed_mps,
        max_speed_mps: max_speed_mps,
        average_grade: average_grade,
        gap_seconds_per_km: gap_seconds_per_km,
        vam_meters_per_hour: vam_meters_per_hour,
        average_heart_rate: hr[:avg],
        max_heart_rate: hr[:max],
        average_cadence: average_cadence,
        calories: cals,
        calorie_model: model,
        hr_zone_seconds: zones,
        relative_effort: relative_effort(zones),
        started_at: @points.find(&:time)&.time,
        bounds: bounds,
        splits: splits,
        streams: streams,
        point_count: @points.size
      )
    end
  end
end
