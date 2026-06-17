require "time"
require "nokogiri"

module Gpx
  # Parses a GPX 1.0/1.1 document into a ParsedTrack. Heart rate and cadence are
  # read from the Garmin TrackPointExtension (and variants) using local-name
  # XPath, so namespace prefixes do not matter.
  #
  #   Gpx::Parser.call(io_or_string) #=> Success(ParsedTrack) | Failure(reason)
  class Parser < ApplicationService
    MAX_BYTES = 25 * 1024 * 1024 # 25 MB
    # Hard ceiling on track points. A 25 MB file of minimal <trkpt> tags can carry
    # ~800k points; computing metrics + best efforts over the full-resolution
    # array is O(n) and synchronous, so cap it to bound worst-case worker CPU
    # (audit MEDIUM-4). 500k points is ~139h at 1 Hz — far beyond any real
    # activity, so this only rejects pathological/adversarial files.
    MAX_POINTS = 500_000

    def initialize(io_or_string, filename: nil)
      @raw = io_or_string.respond_to?(:read) ? io_or_string.read : io_or_string.to_s
      @filename = filename
    end

    def call
      return Failure(:empty_file) if @raw.nil? || @raw.strip.empty?
      return Failure(:too_large) if @raw.bytesize > MAX_BYTES

      # Parse with networking disabled (defense-in-depth against XXE/SSRF); never
      # enable NOENT, so external entities are not resolved.
      doc = Nokogiri::XML(@raw) { |config| config.nonet }
      return Failure(:invalid_xml) if doc.root.nil?
      return Failure(:too_many_points) if doc.xpath("count(//*[local-name()='trkpt'])") > MAX_POINTS

      points = extract_points(doc)
      return Failure(:no_track_points) if points.empty?

      Success(
        ParsedTrack.new(
          points: points,
          name: text_at(doc, "//*[local-name()='trk']/*[local-name()='name']"),
          description: text_at(doc, "//*[local-name()='trk']/*[local-name()='desc']"),
          activity_type: track_type(doc),
          started_at: points.find(&:time)&.time
        )
      )
    rescue Nokogiri::XML::SyntaxError
      Failure(:invalid_xml)
    end

    private

    def extract_points(doc)
      doc.xpath("//*[local-name()='trkpt']").filter_map do |node|
        lat = node["lat"]&.to_f
        lng = node["lon"]&.to_f
        next if lat.nil? || lng.nil?

        Point.new(
          lat: lat,
          lng: lng,
          elevation: child_float(node, "ele"),
          time: child_time(node),
          heart_rate: descendant_int(node, "hr"),
          cadence: descendant_int(node, "cad")
        )
      end
    end

    def child_float(node, name)
      value = node.at_xpath("./*[local-name()='#{name}']")&.text
      value.to_s.strip.empty? ? nil : value.to_f
    end

    def child_time(node)
      value = node.at_xpath("./*[local-name()='time']")&.text
      return nil if value.to_s.strip.empty?

      Time.iso8601(value)
    rescue ArgumentError
      begin
        Time.parse(value)
      rescue ArgumentError
        nil
      end
    end

    def descendant_int(node, name)
      value = node.at_xpath(".//*[local-name()='#{name}']")&.text
      value.to_s.strip.empty? ? nil : value.to_i
    end

    def text_at(doc, xpath)
      doc.at_xpath(xpath)&.text&.strip.presence
    end

    def track_type(doc)
      text_at(doc, "//*[local-name()='trk']/*[local-name()='type']").presence || "run"
    end
  end
end
