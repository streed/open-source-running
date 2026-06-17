require "nokogiri"

module Gpx
  # Serializes a ParsedTrack into a canonical GPX 1.1 document. Used when
  # importing non-GPX sources (TCX, FIT): we normalize everything to GPX so the
  # rest of the pipeline — metrics and shade analysis (which needs per-point
  # <time>) — stays format-agnostic and unchanged.
  #
  #   Gpx::Writer.call(parsed_track) #=> String (GPX XML)
  class Writer
    TPX_NS = "http://www.garmin.com/xmlschemas/TrackPointExtension/v1".freeze
    GPX_NS = "http://www.topografix.com/GPX/1/1".freeze
    CREATOR = "Open Source Running".freeze

    def self.call(track)
      new(track).call
    end

    def initialize(track)
      @track = track
    end

    def call
      Nokogiri::XML::Builder.new(encoding: "UTF-8") do |xml|
        xml.gpx(version: "1.1", creator: CREATOR, xmlns: GPX_NS, "xmlns:gpxtpx" => TPX_NS) do
          xml.trk do
            xml.name_(@track.name) if @track.name.present?
            xml.desc_(@track.description) if @track.description.present?
            xml.type_(@track.activity_type) if @track.activity_type.present?
            xml.trkseg do
              @track.points.each { |point| trackpoint(xml, point) }
            end
          end
        end
      end.to_xml
    end

    private

    def trackpoint(xml, point)
      xml.trkpt(lat: point.lat, lon: point.lng) do
        xml.ele(format("%.3f", point.elevation)) unless point.elevation.nil?
        # Millisecond precision so sub-second (e.g. 10 Hz) samples survive
        # normalization; whole-second timestamps just gain a harmless .000.
        xml.time(point.time.utc.iso8601(3)) if point.time
        next unless point.heart_rate || point.cadence

        xml.extensions do
          xml["gpxtpx"].TrackPointExtension do
            xml["gpxtpx"].hr(point.heart_rate) if point.heart_rate
            xml["gpxtpx"].cad(point.cadence) if point.cadence
          end
        end
      end
    end
  end
end
