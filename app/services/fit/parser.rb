require "tempfile"
require "fit4ruby"

module Fit
  # Parses a Garmin FIT binary into a Gpx::ParsedTrack via fit4ruby. FIT is what
  # Garmin's Activity API pushes and the format of most device-recorded files in
  # a Strava bulk export. The binary decode and semicircle→degree coordinate
  # conversion are handled by fit4ruby; we just map records onto our value object.
  #
  #   Fit::Parser.call(io_or_string) #=> Success(Gpx::ParsedTrack) | Failure(reason)
  class Parser < ApplicationService
    MAX_BYTES = 25 * 1024 * 1024 # 25 MB
    # Hard ceiling on track points to bound worst-case synchronous metric
    # computation, mirroring Gpx::Parser (audit MEDIUM-4).
    MAX_POINTS = 500_000

    def initialize(io_or_string, filename: nil)
      @raw = io_or_string.respond_to?(:read) ? io_or_string.read : io_or_string.to_s
      @filename = filename
    end

    def call
      return Failure(:empty_file) if @raw.nil? || @raw.empty?
      return Failure(:too_large) if @raw.bytesize > MAX_BYTES

      activity = decode
      return Failure(:too_many_points) if Array(activity.records).size > MAX_POINTS

      points = extract_points(activity)
      return Failure(:no_track_points) if points.empty?

      Success(
        Gpx::ParsedTrack.new(
          points: points,
          name: nil,
          description: nil,
          activity_type: sport(activity),
          started_at: points.find(&:time)&.time
        )
      )
    rescue Fit4Ruby::Error, Fit4Ruby::Abort => e
      Failure([ :invalid_fit, e.message ])
    end

    private

    # fit4ruby reads from a file path, so spill the bytes to a temp file.
    def decode
      Tempfile.create([ "import", ".fit" ], binmode: true) do |file|
        file.write(@raw)
        file.flush
        Fit4Ruby.read(file.path)
      end
    end

    def extract_points(activity)
      Array(activity.records).filter_map do |record|
        lat = record.get("position_lat")
        lng = record.get("position_long")
        next if lat.nil? || lng.nil?

        Gpx::Point.new(
          lat: lat,
          lng: lng,
          elevation: record.get("enhanced_altitude") || record.get("altitude"),
          time: record.get("timestamp"),
          heart_rate: int_or_nil(record.get("heart_rate")),
          cadence: int_or_nil(record.get("cadence"))
        )
      end
    end

    def int_or_nil(value)
      value&.round
    end

    # FIT session sport ("running", "cycling", ...); normalized downstream.
    def sport(activity)
      Array(activity.sessions).first&.get("sport").presence || "run"
    end
  end
end
