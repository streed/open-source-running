module Stats
  # Aggregate totals for a user's dashboard. All computed with SQL aggregation
  # over processed activities.
  class Summary
    Totals = Data.define(:count, :distance_meters, :moving_time_seconds, :elevation_gain_meters) do
      def distance_km = distance_meters.to_f / 1000.0
      def any? = count.to_i.positive?
    end

    def initialize(user)
      @user = user
    end

    def all_time = totals_for(scope)
    def this_week = totals_for(scope.where(started_at: Time.current.beginning_of_week..))
    def this_month = totals_for(scope.where(started_at: Time.current.beginning_of_month..))
    def this_year = totals_for(scope.where(started_at: Time.current.beginning_of_year..))

    # Weekly distance totals (meters) for the last `weeks` weeks, oldest first.
    def weekly_distances(weeks: 12)
      from = (weeks - 1).weeks.ago.to_date.beginning_of_week
      grouped = scope.where("started_at >= ?", from.beginning_of_day)
                     .group(Arel.sql("date_trunc('week', started_at)::date"))
                     .sum(:distance_meters)
      normalized = grouped.transform_keys { |key| key.to_date }
      (0...weeks).map do |i|
        week = from + (i * 7)
        { week: week, distance_meters: normalized[week].to_f }
      end
    end

    private

    def scope
      @user.activities.processed_only.where.not(started_at: nil)
    end

    def totals_for(relation)
      row = relation.pick(Arel.sql(<<~SQL.squish))
        COUNT(*),
        COALESCE(SUM(distance_meters), 0),
        COALESCE(SUM(moving_time_seconds), 0),
        COALESCE(SUM(elevation_gain_meters), 0)
      SQL
      Totals.new(
        count: row[0].to_i,
        distance_meters: row[1].to_f,
        moving_time_seconds: row[2].to_i,
        elevation_gain_meters: row[3].to_f
      )
    end
  end
end
