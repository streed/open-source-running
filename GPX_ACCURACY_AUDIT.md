# GPX Analysis Accuracy Audit

A focused audit of the GPX parse → metrics pipeline for numerical accuracy and
precision. The goal: given a GPX file can carry high precision, make sure the
*derived* numbers (distance, elevation, grade, pace/GAP, calories, HR) are as
accurate as the input allows and consistent across code paths.

Pipeline under review: `Gpx/Tcx/Fit::Parser` → `Gpx::ParsedTrack` (`Gpx::Point`)
→ `Metrics::Calculator` (+ `Metrics::Formulas`, `ActivityType`,
`Metrics::BestEfforts`, `Metrics::HeartRateZones`) → persisted on `Activity` /
`ActivityStream`. Imports normalize through `Gpx::Writer`.

Method: multi-agent fan-out across 8 accuracy dimensions, each finding
adversarially verified (real inaccuracy vs. defensible modeling choice) and
quantified. Headline magnitudes were independently reproduced with simulations
against the real `Metrics::Formulas` coefficients.

---

## Fixed in this pass

Each fix shipped with a regression spec.

1. **Grade is now differentiated from *smoothed* elevation, not raw.**
   `Metrics::Calculator#compute` previously computed per-segment grade from raw
   point elevations, then fed it into the convex Minetti / GAP / cycling-power
   models. Sub-meter GPS/barometric elevation noise over the few meters between
   points does **not** average out through a convex function — it biases the
   result one-way high, and *worse the denser the sampling*. On a flat 1 Hz
   track with ±0.8 m elevation noise, this inflated calories **+49%** and made
   grade-adjusted pace read far too fast. Differentiating the 5-point smoothed
   series (already computed for the gain/loss totals) cuts that to **~+2%** and
   makes the on-chart grade trace consistent with the elevation profile.
   *This was also an internal inconsistency:* gain/loss/avg-grade already used
   smoothed elevation while grade/GAP/calories used raw.

2. **Per-split elevation gain/loss uses the same thresholded hysteresis as the
   activity total.** Splits previously summed every wiggle of the smoothed
   series with no threshold, so per-split gains far exceeded (and didn't sum to)
   the activity total. Now each split runs `Formulas.elevation_gain_loss` with
   the same 2.5 m threshold, with the elevation series kept continuous across
   split boundaries.

3. **`Metrics::BestEfforts` applies GPS-spike rejection + a monotonic-time
   guard.** It built cumulative distance from raw haversine with no filtering,
   so a single teleport fix could fabricate an impossibly fast "best effort".
   It now drops over-cap and zero-dt jumps exactly like `Calculator`, and
   accumulates time non-decreasingly (`ImportGpx` passes the activity type's
   speed cap).

4. **Average heart rate is time-weighted.** It was a plain point mean, which is
   biased under uneven sampling (smart recording, paused GPS) and disagreed with
   the (already time-weighted) zone chart. Now weighted by segment time, with a
   point-mean fallback when timing is absent.

5. **Sub-Zone-1 heart rate is excluded from zone time / TRIMP.** The zone
   bucketer did `zone_for(hr) || 0`, dumping warm-up drift and sensor dropouts
   below the Z1 floor into Zone 1 and inflating Edwards TRIMP. Those seconds are
   now excluded.

6. **`Gpx::Writer` preserves sub-second timestamps** (`iso8601(3)`). Whole-second
   truncation collapsed sub-second (e.g. 10 Hz) samples imported via TCX into
   zero-dt segments, corrupting speed/pace. (FIT is already 1 Hz-floored
   upstream by fit4ruby; direct GPX uploads skip the writer.)

7. **The generic `workout`/unknown profile has a sanity speed cap** (50 m/s
   instead of `nil`), so distance-inflating GPS teleports are rejected even for
   unrecognized imported activity types.

8. **Removed the dead ACSM VO₂ path** (`acsm_vo2` / `segment_kcal` /
   `KCAL_PER_LITER_O2`) from `Formulas` — unused (the calculator uses Minetti),
   and a trap in "the single documented home for all math."

9. **Smoothing windows are now defined in physical units, not point counts.**
   `Formulas.windowed_average(values, positions, radius)` smooths elevation over a
   fixed ±20 m of ground distance and speed over a fixed ±5 s, so a 1 Hz track and
   a sparse "smart recording" of the same route get the same de-noising — the old
   fixed 5-point window smoothed 5 s at 1 Hz but 30–60 s on sparse data. On the
   existing 545-activity dataset the change is conservative (GAP ~1–4% on the
   noisiest decile, elevation gain ≈ unchanged); its value is bounding the
   convexity blow-up on dense/noisy imports (the regression spec holds calorie
   inflation on noisy 1 Hz data to ~+2% vs ~+49% before).

**All 545 stored activities were reprocessed** (`Activities::ImportGpx`,
re-derived from each source GPX, 0 failures) after these changes landed.

---

## Deferred — modeling judgment calls (not auto-changed)

Verified as real-but-defensible; each is a product/modeling decision, not a
clear bug. Listed with the trade-off so they can be decided deliberately.

- **Elevation noise rejection (smoothing + 2.5 m threshold) is weak at 1 Hz**, so
  flat tracks still accrue some phantom gain. Consider a stronger smoother or a
  distance-based threshold.
- **Distance is 2D horizontal only** (no slope/3D distance). Under-counts on
  steep terrain; Strava also reports 2D, so this is defensible but worth a
  conscious choice. It also feeds the Minetti distance term.
- **`max_speed` is the max of a 5-point smoothed series** → systematically below
  the true instantaneous peak. Intentional noise control, but a separate raw
  peak could be reported.
- **`average_speed` = total distance / *moving* time** (mismatched numerator/
  denominator); **`average_grade`** is net drift (first vs. last), not route
  grade.
- **Positional (lat/lng) noise is unsmoothed**, so haversine over jittery fixes
  slightly over-counts distance; stationary GPS drift counts into distance
  (`moving?` gates time but not distance).
- **Cadence doubling** keys on a hard 120 spm boundary; **`DEFAULT_MAX_HR` is a
  fixed 190** (not age-derived) when the user hasn't set a max HR.
- **Cycling defaults** (Crr 0.005, CdA 0.32, ρ 1.225, drivetrain 0.98, bike 8 kg)
  ignore altitude/temperature/position/surface; grade goes into `atan`
  unclamped (Minetti clamps to ±0.45).

---

## Ruled out (verified correct)

Reassuring negatives from the audit:

- Minetti **walk** flat cost 2.5 and **run** flat cost 3.6 match the published
  2002 polynomials.
- `resting_kcal` added on top of Minetti net cost is **correct**, not
  double-counting (Minetti is net mechanical cost above resting).
- Karvonen / %HRmax selection, zone floors, and Edwards TRIMP weighting are
  correct; `hr_zone_seconds` / `relative_effort` are properly time-weighted.
- Stream downsampling to 2000 points is **display-only** — no metric uses
  downsampled data (metrics run at full resolution).
- Canonical-GPX coordinate and elevation serialization is effectively lossless.
- `BestEfforts#fastest_window` two-pointer sweep + start-edge interpolation is
  correct.
