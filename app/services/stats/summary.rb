module Stats
  # Aggregate totals for a user's dashboard. All computed with SQL aggregation
  # over processed activities.
  class Summary
    Totals = Data.define(:count, :distance_meters, :moving_time_seconds, :elevation_gain_meters) do
      def distance_km = distance_meters.to_f / 1000.0
      def any? = count.to_i.positive?
    end

    ShadeTotals = Data.define(:sun_seconds, :shade_seconds) do
      def total_seconds = sun_seconds + shade_seconds
      def any? = total_seconds.positive?
      def sun_percent = total_seconds.zero? ? 0.0 : (sun_seconds * 100.0 / total_seconds).round(1)
      def shade_percent = total_seconds.zero? ? 0.0 : (shade_seconds * 100.0 / total_seconds).round(1)
    end

    def initialize(user)
      @user = user
    end

    def all_time = totals_for(scope)
    def this_week = totals_for(scope.where(started_at: Time.current.beginning_of_week..))
    def this_month = totals_for(scope.where(started_at: Time.current.beginning_of_month..))
    def this_year = totals_for(scope.where(started_at: Time.current.beginning_of_year..))

    # Weekly distance totals (meters) for the last `weeks` weeks, oldest first.
    # Bucketed by the user's LOCAL calendar week (Time.zone is set to their profile
    # zone per request), so an evening or early-morning run lands in the week the
    # runner actually ran it rather than the UTC week. Done in Ruby for the same
    # reason as shade_by_hour: Postgres' AT TIME ZONE can't parse Rails zone names.
    #
    # Deliberately the VIEWER's profile zone, not each activity's own recorded zone
    # (Activity#started_at_local): the dashboard is the runner's personal calendar,
    # so "this week" means their week. The two only diverge for runs recorded in a
    # different zone (travel); there, the chart follows the viewer's calendar.
    def weekly_distances(weeks: 12)
      first_week_start = (weeks - 1).weeks.ago.beginning_of_week
      totals = Hash.new(0.0)
      scope.where(started_at: first_week_start..)
           .pluck(:started_at, :distance_meters).each do |started_at, meters|
        monday = started_at.in_time_zone.to_date.beginning_of_week
        totals[monday] += meters.to_f
      end
      first_monday = first_week_start.to_date
      (0...weeks).map do |i|
        monday = first_monday + (i * 7)
        { week: monday, distance_meters: totals[monday] }
      end
    end

    # Total time in sun vs shade across all of the user's analyzed activities.
    def shade_totals
      row = shade_scope.pick(Arel.sql(<<~SQL.squish))
        COALESCE(SUM(shade_analyses.sun_seconds), 0),
        COALESCE(SUM(shade_analyses.shade_seconds), 0)
      SQL
      ShadeTotals.new(sun_seconds: row[0].to_f, shade_seconds: row[1].to_f)
    end

    # Sun/shade seconds bucketed by local hour of day (index 0..23) — for spotting
    # the times of day a runner is most exposed to sun. Bucketed in Ruby because
    # the tz column holds Rails zone names Postgres' AT TIME ZONE can't parse.
    def shade_by_hour
      hours = Array.new(24) { [ 0.0, 0.0 ] }
      shade_scope.pluck(:started_at, :time_zone,
                        Arel.sql("shade_analyses.sun_seconds"),
                        Arel.sql("shade_analyses.shade_seconds")).each do |started_at, zone, sun, shade|
        next unless started_at

        h = local_hour(started_at, zone)
        hours[h][0] += sun.to_f
        hours[h][1] += shade.to_f
      end
      hours.map { |sun, shade| ShadeTotals.new(sun_seconds: sun, shade_seconds: shade) }
    end

    private

    def scope
      @user.activities.processed_only.where.not(started_at: nil)
    end

    def shade_scope
      scope.joins(:shade_analysis).merge(ShadeAnalysis.processed)
    end

    def local_hour(started_at, zone)
      tz = (ActiveSupport::TimeZone[zone.to_s] if zone.present?) || Time.zone
      started_at.in_time_zone(tz).hour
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
