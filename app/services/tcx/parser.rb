require "time"
require "nokogiri"

module Tcx
  # Parses a Garmin TCX (Training Center XML) document into a Gpx::ParsedTrack —
  # the shared parsed-track representation. Uses local-name XPath so namespace
  # prefixes (ns3:, etc.) don't matter, mirroring Gpx::Parser.
  #
  #   Tcx::Parser.call(io_or_string) #=> Success(Gpx::ParsedTrack) | Failure(reason)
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
      return Failure(:empty_file) if @raw.nil? || @raw.strip.empty?
      return Failure(:too_large) if @raw.bytesize > MAX_BYTES

      doc = Nokogiri::XML(@raw) { |config| config.nonet }
      return Failure(:invalid_xml) if doc.root.nil?
      return Failure(:too_many_points) if doc.xpath("count(//*[local-name()='Trackpoint'])") > MAX_POINTS

      points = extract_points(doc)
      return Failure(:no_track_points) if points.empty?

      Success(
        Gpx::ParsedTrack.new(
          points: points,
          name: text_at(doc, "//*[local-name()='Activity']/*[local-name()='Notes']"),
          description: nil,
          activity_type: sport(doc),
          started_at: points.find(&:time)&.time
        )
      )
    rescue Nokogiri::XML::SyntaxError
      Failure(:invalid_xml)
    end

    private

    def extract_points(doc)
      doc.xpath("//*[local-name()='Trackpoint']").filter_map do |node|
        lat = float_at(node, "./*[local-name()='Position']/*[local-name()='LatitudeDegrees']")
        lng = float_at(node, "./*[local-name()='Position']/*[local-name()='LongitudeDegrees']")
        next if lat.nil? || lng.nil?

        Gpx::Point.new(
          lat: lat,
          lng: lng,
          elevation: float_at(node, "./*[local-name()='AltitudeMeters']"),
          time: time_at(node, "./*[local-name()='Time']"),
          heart_rate: int_at(node, "./*[local-name()='HeartRateBpm']/*[local-name()='Value']"),
          cadence: cadence(node)
        )
      end
    end

    # Plain <Cadence> (cycling) or the running-cadence activity extension.
    def cadence(node)
      int_at(node, "./*[local-name()='Cadence']") ||
        int_at(node, ".//*[local-name()='RunCadence']")
    end

    def float_at(node, xpath)
      value = node.at_xpath(xpath)&.text
      value.to_s.strip.empty? ? nil : value.to_f
    end

    def int_at(node, xpath)
      value = node.at_xpath(xpath)&.text
      value.to_s.strip.empty? ? nil : value.to_i
    end

    def time_at(node, xpath)
      value = node.at_xpath(xpath)&.text
      return nil if value.to_s.strip.empty?

      Time.iso8601(value)
    rescue ArgumentError
      begin
        Time.parse(value)
      rescue ArgumentError
        nil
      end
    end

    def text_at(doc, xpath)
      doc.at_xpath(xpath)&.text&.strip.presence
    end

    # The TCX Sport attribute ("Running"/"Biking"/"Other"); normalized downstream.
    def sport(doc)
      doc.at_xpath("//*[local-name()='Activity']")&.[]("Sport").presence || "run"
    end
  end
end
