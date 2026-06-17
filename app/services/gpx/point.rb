module Gpx
  # A single GPS track point. Immutable value object. `elevation`, `time`,
  # `heart_rate` and `cadence` may be nil when the recording device did not
  # provide them.
  Point = Data.define(:lat, :lng, :elevation, :time, :heart_rate, :cadence)
end
