require "rails_helper"

RSpec.describe Routes::Heatmap do
  let(:user) { create(:user) }

  def processed_with_route(owner: user, lats:, lngs:, started_at: Time.utc(2024, 6, 1, 13, 0, 0))
    activity = create(:activity, :processed, user: owner, started_at: started_at)
    activity.create_activity_stream!(point_count: lats.size, data: { "lat" => lats, "lng" => lngs })
    activity
  end

  it "aggregates a user's processed routes into [lat, lng] line arrays" do
    processed_with_route(lats: [ 45.0, 45.01 ], lngs: [ -122.0, -122.01 ])

    result = described_class.call(user).value!

    expect(result).to be_any
    expect(result.routes).to eq([ [ [ 45.0, -122.0 ], [ 45.01, -122.01 ] ] ])
    expect(result.activity_count).to eq(1)
    expect(result.point_count).to eq(2)
  end

  it "computes the bounding box across every kept point" do
    processed_with_route(lats: [ 45.0, 45.02 ], lngs: [ -122.0, -122.03 ], started_at: Time.utc(2024, 6, 2))
    processed_with_route(lats: [ 44.98, 45.05 ], lngs: [ -121.95, -122.01 ], started_at: Time.utc(2024, 6, 1))

    result = described_class.call(user).value!

    expect(result.routes.size).to eq(2)
    expect(result.bounds).to eq([ [ 44.98, -122.03 ], [ 45.05, -121.95 ] ])
  end

  it "orders newest activity first" do
    older = processed_with_route(lats: [ 1.0, 1.1 ], lngs: [ 1.0, 1.1 ], started_at: Time.utc(2024, 1, 1))
    newer = processed_with_route(lats: [ 2.0, 2.1 ], lngs: [ 2.0, 2.1 ], started_at: Time.utc(2024, 12, 1))

    result = described_class.call(user).value!

    expect(result.routes.first).to eq([ [ 2.0, 2.0 ], [ 2.1, 2.1 ] ])
    expect(result.routes.last).to eq([ [ 1.0, 1.0 ], [ 1.1, 1.1 ] ])
    expect([ older, newer ].map(&:id)).to all(be_present)
  end

  it "excludes other users' activities" do
    other = create(:user)
    processed_with_route(owner: other, lats: [ 10.0, 10.1 ], lngs: [ 10.0, 10.1 ])

    result = described_class.call(user).value!

    expect(result).not_to be_any
    expect(result.routes).to be_empty
    expect(result.bounds).to be_nil
  end

  it "ignores activities that are not processed" do
    pending_activity = create(:activity, user: user, status: :pending)
    pending_activity.create_activity_stream!(point_count: 2, data: { "lat" => [ 1.0, 1.1 ], "lng" => [ 1.0, 1.1 ] })

    result = described_class.call(user).value!

    expect(result).not_to be_any
  end

  it "skips processed activities with fewer than two coordinates (e.g. treadmill)" do
    processed_with_route(lats: [ 45.0 ], lngs: [ -122.0 ])

    result = described_class.call(user).value!

    expect(result).not_to be_any
  end

  it "downsamples routes longer than the per-route cap" do
    n = described_class::MAX_POINTS_PER_ROUTE + 250
    lats = Array.new(n) { |i| 45.0 + (i / 100_000.0) }
    lngs = Array.new(n) { |i| -122.0 - (i / 100_000.0) }
    processed_with_route(lats: lats, lngs: lngs)

    result = described_class.call(user).value!

    route = result.routes.first
    expect(route.size).to eq(described_class::MAX_POINTS_PER_ROUTE)
    # the final point is preserved so the route end doesn't drift
    expect(route.last).to eq([ lats.last, lngs.last ])
  end

  it "returns an empty, non-truncated result when there are no routes" do
    result = described_class.call(user).value!

    expect(result).not_to be_any
    expect(result.routes).to eq([])
    expect(result.bounds).to be_nil
    expect(result.point_count).to eq(0)
    expect(result.truncated).to be(false)
  end

  it "orders activities without a start time last (NULLS LAST)" do
    processed_with_route(lats: [ 1.0, 1.1 ], lngs: [ 1.0, 1.1 ], started_at: nil)
    processed_with_route(lats: [ 2.0, 2.1 ], lngs: [ 2.0, 2.1 ], started_at: Time.utc(2024, 6, 1))

    result = described_class.call(user).value!

    expect(result.routes.size).to eq(2)
    expect(result.routes.first).to eq([ [ 2.0, 2.0 ], [ 2.1, 2.1 ] ]) # dated route first
    expect(result.routes.last).to eq([ [ 1.0, 1.0 ], [ 1.1, 1.1 ] ])  # nil started_at last
  end

  describe "payload caps" do
    it "truncates and flags when the route cap is hit, keeping the newest" do
      stub_const("#{described_class}::MAX_ROUTES", 1)
      processed_with_route(lats: [ 1.0, 1.1 ], lngs: [ 1.0, 1.1 ], started_at: Time.utc(2024, 1, 1))
      processed_with_route(lats: [ 2.0, 2.1 ], lngs: [ 2.0, 2.1 ], started_at: Time.utc(2024, 2, 1))

      result = described_class.call(user).value!

      expect(result.routes.size).to eq(1)
      expect(result.truncated).to be(true)
      expect(result.routes.first).to eq([ [ 2.0, 2.0 ], [ 2.1, 2.1 ] ]) # newest survives
    end

    it "truncates and flags when the point budget is exhausted" do
      stub_const("#{described_class}::MAX_TOTAL_POINTS", 3)
      processed_with_route(lats: [ 2.0, 2.1 ], lngs: [ 2.0, 2.1 ], started_at: Time.utc(2024, 2, 1))
      processed_with_route(lats: [ 1.0, 1.1 ], lngs: [ 1.0, 1.1 ], started_at: Time.utc(2024, 1, 1))

      result = described_class.call(user).value!

      expect(result.routes.size).to eq(1)
      expect(result.point_count).to be <= 3
      expect(result.truncated).to be(true)
    end

    it "does not flag truncation when only unusable (sub-2-point) tracks fill the sentinel row" do
      stub_const("#{described_class}::MAX_ROUTES", 1)
      processed_with_route(lats: [ 1.0, 1.1 ], lngs: [ 1.0, 1.1 ], started_at: Time.utc(2024, 2, 1))
      processed_with_route(lats: [ 9.0 ], lngs: [ 9.0 ], started_at: Time.utc(2024, 1, 1)) # treadmill, skipped

      result = described_class.call(user).value!

      expect(result.routes.size).to eq(1)
      expect(result.truncated).to be(false)
    end
  end

  describe "caching" do
    let(:memory_cache) { ActiveSupport::Cache::MemoryStore.new }

    before { allow(Rails).to receive(:cache).and_return(memory_cache) }

    it "builds once and serves the cached payload while the set is unchanged" do
      processed_with_route(lats: [ 45.0, 45.01 ], lngs: [ -122.0, -122.01 ])

      expect_any_instance_of(described_class).to receive(:build).once.and_call_original
      3.times { described_class.call(user) }
    end

    it "rebuilds after a processed activity is added" do
      processed_with_route(lats: [ 45.0, 45.01 ], lngs: [ -122.0, -122.01 ])
      expect(described_class.call(user).value!.activity_count).to eq(1)

      processed_with_route(lats: [ 44.0, 44.01 ], lngs: [ -121.0, -121.01 ], started_at: Time.utc(2024, 7, 1))
      expect(described_class.call(user).value!.activity_count).to eq(2)
    end

    it "rebuilds after a stream is rewritten (updated_at bumped via touch)" do
      activity = processed_with_route(lats: [ 45.0, 45.01 ], lngs: [ -122.0, -122.01 ])
      expect(described_class.call(user).value!.point_count).to eq(2)

      activity.activity_stream.update!(
        point_count: 3,
        data: { "lat" => [ 45.0, 45.01, 45.02 ], "lng" => [ -122.0, -122.01, -122.02 ] }
      )
      expect(described_class.call(user).value!.point_count).to eq(3)
    end

    it "keys the cache per user (no cross-user bleed)" do
      processed_with_route(owner: create(:user), lats: [ 10.0, 10.1 ], lngs: [ 10.0, 10.1 ])
      processed_with_route(lats: [ 45.0, 45.01 ], lngs: [ -122.0, -122.01 ])

      expect(described_class.call(user).value!.routes).to eq([ [ [ 45.0, -122.0 ], [ 45.01, -122.01 ] ] ])
    end
  end
end
