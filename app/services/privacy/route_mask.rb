module Privacy
  # Trims the start and end of a route so a shared map never reveals where an
  # activity began or ended (home/work). Removes leading points within
  # `radius_meters` of the original start and trailing points within
  # `radius_meters` of the original end, leaving the safe middle. A radius of 0
  # (or fewer than two points) disables masking.
  #
  #   Privacy::RouteMask.call([[lat, lng], ...], radius_meters: 1000) #=> [[lat, lng], ...]
  class RouteMask
    # The route broken into the start/end portions a shared link hides and the
    # safe middle it reveals. Boundary points are shared between adjacent pieces
    # so they draw as one continuous line. `visible` is exactly what #call
    # returns.
    Split = Data.define(:hidden_start, :visible, :hidden_end)

    def self.call(coordinates, radius_meters:)
      new(coordinates, radius_meters).call
    end

    # Same masking, but returns the hidden + visible pieces so the owner can
    # preview what viewers won't see.
    def self.split(coordinates, radius_meters:)
      new(coordinates, radius_meters).split
    end

    def initialize(coordinates, radius_meters)
      @coordinates = coordinates
      @radius = radius_meters.to_f
    end

    def call
      split.visible
    end

    def split
      return Split.new(hidden_start: [], visible: @coordinates, hidden_end: []) if @radius <= 0 || @coordinates.size < 2

      start_anchor = @coordinates.first
      end_anchor = @coordinates.last
      first = @coordinates.index { |lat, lng| beyond?(lat, lng, start_anchor) }
      last = @coordinates.rindex { |lat, lng| beyond?(lat, lng, end_anchor) }
      # Whole route sits inside a zone (e.g. a short loop from home) → hide it all.
      return Split.new(hidden_start: @coordinates, visible: [], hidden_end: []) if first.nil? || last.nil? || first > last

      Split.new(
        hidden_start: @coordinates[0..first],
        visible: @coordinates[first..last],
        hidden_end: @coordinates[last..]
      )
    end

    private

    def beyond?(lat, lng, anchor)
      Metrics::Formulas.haversine_distance(anchor[0], anchor[1], lat, lng) > @radius
    end
  end
end
