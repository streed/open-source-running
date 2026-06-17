module Gpx
  # The result of parsing a GPX document: an ordered list of Points plus
  # metadata pulled from the <trk> element.
  ParsedTrack = Data.define(:points, :name, :description, :activity_type, :started_at) do
    def empty?
      points.empty?
    end

    # True when at least one point carries a timestamp. Shade analysis and
    # time-based metrics require this.
    def timestamped?
      points.any?(&:time)
    end
  end
end
