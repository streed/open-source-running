module Metrics
  # Pure geometric and physiological formulas. This module is the analytical
  # core of the app: every number shown on an activity ultimately comes from
  # here. Some values (GAP, calories) are ESTIMATES based on published models
  # and are documented inline so they can be scrutinised and tuned.
  module Formulas
    module_function

    # Mean Earth radius (IUGG), in meters.
    EARTH_RADIUS_M = 6_371_008.8

    # Great-circle distance between two WGS84 points in meters (Haversine).
    # Haversine is accurate to well within GPS error for the short segments
    # between consecutive track points, and is far cheaper than Vincenty.
    def haversine_distance(lat1, lon1, lat2, lon2)
      rad = Math::PI / 180.0
      dlat = (lat2 - lat1) * rad
      dlon = (lon2 - lon1) * rad
      a = (Math.sin(dlat / 2)**2) +
          (Math.cos(lat1 * rad) * Math.cos(lat2 * rad) * (Math.sin(dlon / 2)**2))
      2 * EARTH_RADIUS_M * Math.asin([ Math.sqrt(a), 1.0 ].min)
    end

    # Centered moving-average smoother whose window is defined by a POSITION axis
    # (cumulative distance or time) and a ± `radius` in those units, NOT a fixed
    # number of points. This keeps the de-noising strength physically consistent
    # regardless of the recording rate — a 1 Hz track and a sparse "smart
    # recording" of the same route get the same metres/seconds of smoothing.
    #
    # `positions` must be monotonic non-decreasing and parallel to `values`. nil
    # values are skipped; a point whose window holds no real value keeps its own.
    # Linear time via a forward-only sliding window.
    def windowed_average(values, positions, radius)
      n = values.size
      return values.dup if n < 2 || radius <= 0

      result = Array.new(n)
      lo = 0
      hi = 0
      sum = 0.0
      count = 0

      n.times do |i|
        center = positions[i]
        while hi < n && positions[hi] <= center + radius
          if values[hi]
            sum += values[hi]
            count += 1
          end
          hi += 1
        end
        while positions[lo] < center - radius
          if values[lo]
            sum -= values[lo]
            count -= 1
          end
          lo += 1
        end
        result[i] = count.positive? ? sum / count : values[i]
      end

      result
    end

    # Accumulate elevation gain/loss from (ideally smoothed) elevations, only
    # counting sustained changes beyond `threshold` meters so GPS jitter does
    # not inflate totals. Returns [gain_m, loss_m].
    def elevation_gain_loss(elevations, threshold: 3.0)
      elev = elevations.compact
      return [ 0.0, 0.0 ] if elev.size < 2

      gain = 0.0
      loss = 0.0
      reference = elev.first
      elev.each do |e|
        delta = e - reference
        if delta >= threshold
          gain += delta
          reference = e
        elsif delta <= -threshold
          loss += -delta
          reference = e
        end
      end
      [ gain.round(1), loss.round(1) ]
    end

    # Minetti (2002) energy cost of running (J/kg/m) as a function of gradient
    # `i` (rise/run, as a fraction). Flat running costs 3.6 J/kg/m.
    MINETTI_FLAT_COST = 3.6
    def minetti_cost(gradient)
      i = gradient.clamp(-0.45, 0.45)
      (155.4 * (i**5)) - (30.4 * (i**4)) - (43.3 * (i**3)) +
        (46.3 * (i**2)) + (19.5 * i) + 3.6
    end

    # Grade-adjustment factor: how much harder than flat a gradient is. Used to
    # convert real distance into flat-equivalent distance for GAP.
    def grade_adjustment(gradient)
      minetti_cost(gradient) / MINETTI_FLAT_COST
    end

    J_PER_KCAL = 4184.0
    GRAVITY = 9.8067

    # Minetti (2002) energy cost of WALKING (J/kg/m). Distinct coefficients from
    # running — walking is cheapest around a gentle ~ -10% downhill.
    def minetti_walk_cost(gradient)
      i = gradient.clamp(-0.45, 0.45)
      (280.5 * (i**5)) - (58.7 * (i**4)) - (76.8 * (i**3)) +
        (51.9 * (i**2)) + (19.6 * i) + 2.5
    end

    # kcal for one segment from an energy cost (J/kg/m), body mass and distance.
    def minetti_segment_kcal(cost_j_per_kg_m, weight_kg, distance_m)
      return 0.0 if weight_kg.to_f <= 0 || distance_m.to_f <= 0

      (cost_j_per_kg_m * weight_kg * distance_m) / J_PER_KCAL
    end

    # Estimated mechanical power (watts) to ride at a given speed/grade, from a
    # rolling-resistance + gravity + aero-drag model. Coasting/braking clamps to 0.
    def cycling_power_watts(speed_mps, gradient, total_mass_kg, crr: 0.005, cda: 0.32, rho: 1.225, drivetrain: 0.98)
      return 0.0 if speed_mps <= 0 || total_mass_kg.to_f <= 0

      slope = Math.atan(gradient)
      rolling = crr * total_mass_kg * GRAVITY * Math.cos(slope)
      gravity = total_mass_kg * GRAVITY * Math.sin(slope)
      drag = 0.5 * rho * cda * (speed_mps**2)
      power = speed_mps * (rolling + gravity + drag) / drivetrain
      [ power, 0.0 ].max
    end

    # kcal for one cycling segment. ~1 kJ of mechanical work ≈ 1 kcal burned
    # (the 4.184 J/cal factor and ~24% gross efficiency cancel), so kcal ≈ kJ.
    def cycling_segment_kcal(speed_mps, gradient, total_mass_kg, seconds)
      return 0.0 if seconds.to_f <= 0

      watts = cycling_power_watts(speed_mps, gradient, total_mass_kg)
      watts * seconds / 1000.0
    end
  end
end
