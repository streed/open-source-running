# Per-activity-type configuration that drives the metrics calculator and the UI.
# Keeping it in one registry (rather than branching scattered through the code)
# means thresholds and conventions are tunable in one place, and unknown/imported
# types fall back to a safe generic "workout" profile.
class ActivityType
  Profile = Data.define(
    :key, :label, :family, :primary_metric, :moving_threshold_mps,
    :max_speed_mps, :applies_gap, :cadence_kind, :calorie_model
  ) do
    def pace? = primary_metric == :pace
    def speed? = primary_metric == :speed
    def foot? = family == :foot
    def wheel? = family == :wheel
    def applies_gap? = applies_gap
    def shows_calories? = calorie_model != :none

    def cadence_unit
      { steps: "spm", rpm: "rpm" }[cadence_kind]
    end
  end

  REGISTRY = {
    "run" => Profile.new(key: "run", label: "Run", family: :foot, primary_metric: :pace,
                         moving_threshold_mps: 0.8, max_speed_mps: 7.0, applies_gap: true,
                         cadence_kind: :steps, calorie_model: :minetti_run),
    "trail_run" => Profile.new(key: "trail_run", label: "Trail Run", family: :foot, primary_metric: :pace,
                               moving_threshold_mps: 0.6, max_speed_mps: 7.0, applies_gap: true,
                               cadence_kind: :steps, calorie_model: :minetti_run),
    "walk" => Profile.new(key: "walk", label: "Walk", family: :foot, primary_metric: :pace,
                          moving_threshold_mps: 0.3, max_speed_mps: 5.0, applies_gap: true,
                          cadence_kind: :steps, calorie_model: :minetti_walk),
    "hike" => Profile.new(key: "hike", label: "Hike", family: :foot, primary_metric: :pace,
                          moving_threshold_mps: 0.3, max_speed_mps: 5.0, applies_gap: true,
                          cadence_kind: :none, calorie_model: :minetti_walk),
    "ride" => Profile.new(key: "ride", label: "Ride", family: :wheel, primary_metric: :speed,
                          moving_threshold_mps: 0.5, max_speed_mps: 25.0, applies_gap: false,
                          cadence_kind: :rpm, calorie_model: :cycling),
    "mountain_bike_ride" => Profile.new(key: "mountain_bike_ride", label: "Mountain Bike Ride", family: :wheel,
                                        primary_metric: :speed, moving_threshold_mps: 0.8, max_speed_mps: 25.0,
                                        applies_gap: false, cadence_kind: :rpm, calorie_model: :cycling),
    "gravel_ride" => Profile.new(key: "gravel_ride", label: "Gravel Ride", family: :wheel, primary_metric: :speed,
                                 moving_threshold_mps: 0.8, max_speed_mps: 25.0, applies_gap: false,
                                 cadence_kind: :rpm, calorie_model: :cycling),
    "e_bike_ride" => Profile.new(key: "e_bike_ride", label: "E-Bike Ride", family: :wheel, primary_metric: :speed,
                                 moving_threshold_mps: 0.5, max_speed_mps: 30.0, applies_gap: false,
                                 cadence_kind: :rpm, calorie_model: :none),
    "workout" => Profile.new(key: "workout", label: "Workout", family: :other, primary_metric: :pace,
                             moving_threshold_mps: 0.5, max_speed_mps: 50.0, applies_gap: false,
                             cadence_kind: :none, calorie_model: :none)
  }.freeze

  DEFAULT_KEY = "workout"

  # Common aliases from other tools / GPX <type> values.
  ALIASES = {
    "running" => "run", "trailrun" => "trail_run", "trail" => "trail_run",
    "walking" => "walk", "hiking" => "hike",
    "cycling" => "ride", "bike" => "ride", "biking" => "ride", "cycle" => "ride",
    "virtualride" => "ride", "virtual_ride" => "ride",
    "mtb" => "mountain_bike_ride", "mountainbikeride" => "mountain_bike_ride", "mountain_biking" => "mountain_bike_ride",
    "gravel" => "gravel_ride", "ebike" => "e_bike_ride", "ebikeride" => "e_bike_ride", "e_bike" => "e_bike_ride"
  }.freeze

  def self.normalize(raw)
    key = raw.to_s.strip.downcase.gsub(/[\s-]+/, "_")
    key = ALIASES.fetch(key, key)
    REGISTRY.key?(key) ? key : DEFAULT_KEY
  end

  def self.for(raw)
    REGISTRY.fetch(normalize(raw))
  end

  def self.all
    REGISTRY.values
  end

  # Options for a <select> of the fully supported types (excludes the generic
  # workout fallback).
  def self.options
    all.reject { |p| p.key == DEFAULT_KEY }.map { |p| [ p.label, p.key ] }
  end
end
