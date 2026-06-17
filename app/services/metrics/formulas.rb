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

    # Centered moving-average smoother used to tame GPS/elevation noise.
    # Returns an array the same length as the input.
    def moving_average(values, window: 5)
      return values if window <= 1 || values.size < 2

      half = window / 2
      values.each_index.map do |i|
        lo = [ 0, i - half ].max
        hi = [ values.size - 1, i + half ].min
        slice = values[lo..hi].compact
        slice.empty? ? values[i] : (slice.sum.to_f / slice.size)
      end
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

    # ACSM running VO2 (ml/kg/min) for a speed (m/s) and gradient. Inclines add
    # cost; declines are not credited (the model clamps grade at 0).
    def acsm_vo2(speed_mps, gradient)
      v_m_per_min = speed_mps * 60.0
      grade = [ gradient, 0.0 ].max
      3.5 + (0.2 * v_m_per_min) + (0.9 * v_m_per_min * grade)
    end

    # ~5 kcal are burned per liter of oxygen consumed.
    KCAL_PER_LITER_O2 = 5.0

    # Energy expenditure for a single segment, in kcal. Requires body weight;
    # returns 0 when weight is unknown so the total can be hidden by the caller.
    def segment_kcal(speed_mps, gradient, weight_kg, seconds)
      return 0.0 if weight_kg.to_f <= 0 || seconds.to_f <= 0

      vo2 = acsm_vo2(speed_mps, gradient) # ml/kg/min
      liters = (vo2 / 1000.0) * weight_kg * (seconds / 60.0)
      liters * KCAL_PER_LITER_O2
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
