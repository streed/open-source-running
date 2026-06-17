require "rails_helper"

RSpec.describe Routes::StartPoints do
  let(:user) { create(:user) }

  def processed_with_route(owner: user, lats:, lngs:, title: "Morning run", started_at: Time.utc(2024, 6, 1, 13, 0, 0))
    activity = create(:activity, :processed, user: owner, title: title, started_at: started_at)
    activity.create_activity_stream!(point_count: lats.size, data: { "lat" => lats, "lng" => lngs })
    activity
  end

  it "returns one pin at the first coordinate of each processed activity" do
    activity = processed_with_route(lats: [ 45.0, 45.01 ], lngs: [ -122.0, -122.01 ])

    result = described_class.call(user).value!

    expect(result).to be_any
    expect(result.count).to eq(1)
    marker = result.markers.first
    expect(marker.lat).to eq(45.0)
    expect(marker.lng).to eq(-122.0)
    expect(marker.param).to eq(activity.public_id)
    expect(marker.title).to eq("Morning run")
  end

  it "falls back to the generated display title when an activity is untitled" do
    activity = processed_with_route(lats: [ 1.0, 1.1 ], lngs: [ 1.0, 1.1 ], title: nil)

    marker = described_class.call(user).value!.markers.first

    expect(marker.title).to eq(activity.display_title)
    expect(marker.title).to be_present
  end

  it "computes the bounding box across every pin" do
    processed_with_route(lats: [ 45.0, 45.02 ], lngs: [ -122.0, -122.03 ], started_at: Time.utc(2024, 6, 2))
    processed_with_route(lats: [ 44.98, 45.05 ], lngs: [ -121.95, -122.01 ], started_at: Time.utc(2024, 6, 1))

    result = described_class.call(user).value!

    # Only the START points (45.0/-122.0 and 44.98/-121.95) bound the box.
    expect(result.bounds).to eq([ [ 44.98, -122.0 ], [ 45.0, -121.95 ] ])
  end

  it "orders newest activity first" do
    processed_with_route(lats: [ 1.0, 1.1 ], lngs: [ 1.0, 1.1 ], started_at: Time.utc(2024, 1, 1))
    processed_with_route(lats: [ 2.0, 2.1 ], lngs: [ 2.0, 2.1 ], started_at: Time.utc(2024, 12, 1))

    result = described_class.call(user).value!

    expect(result.markers.map(&:lat)).to eq([ 2.0, 1.0 ])
  end

  it "excludes other users' activities" do
    other = create(:user)
    processed_with_route(owner: other, lats: [ 10.0, 10.1 ], lngs: [ 10.0, 10.1 ])

    result = described_class.call(user).value!

    expect(result).not_to be_any
    expect(result.bounds).to be_nil
  end

  it "ignores activities that are not processed" do
    pending_activity = create(:activity, user: user, status: :pending)
    pending_activity.create_activity_stream!(point_count: 2, data: { "lat" => [ 1.0, 1.1 ], "lng" => [ 1.0, 1.1 ] })

    expect(described_class.call(user).value!).not_to be_any
  end

  it "skips processed activities without GPS coordinates (e.g. treadmill)" do
    activity = create(:activity, :processed, user: user)
    activity.create_activity_stream!(point_count: 0, data: { "lat" => [], "lng" => [] })

    expect(described_class.call(user).value!).not_to be_any
  end

  it "skips processed activities that have no stream at all" do
    create(:activity, :processed, user: user)

    expect(described_class.call(user).value!).not_to be_any
  end

  it "returns an empty, non-truncated result when there are no activities" do
    result = described_class.call(user).value!

    expect(result).not_to be_any
    expect(result.markers).to eq([])
    expect(result.bounds).to be_nil
    expect(result.truncated).to be(false)
  end

  it "orders activities without a start time last (NULLS LAST)" do
    processed_with_route(lats: [ 1.0, 1.1 ], lngs: [ 1.0, 1.1 ], started_at: nil)
    processed_with_route(lats: [ 2.0, 2.1 ], lngs: [ 2.0, 2.1 ], started_at: Time.utc(2024, 6, 1))

    result = described_class.call(user).value!

    expect(result.markers.map(&:lat)).to eq([ 2.0, 1.0 ]) # dated pin first, nil started_at last
  end

  describe "payload cap" do
    it "truncates and flags when the marker cap is hit, keeping the newest" do
      stub_const("#{described_class}::MAX_MARKERS", 1)
      processed_with_route(lats: [ 1.0, 1.1 ], lngs: [ 1.0, 1.1 ], started_at: Time.utc(2024, 1, 1))
      processed_with_route(lats: [ 2.0, 2.1 ], lngs: [ 2.0, 2.1 ], started_at: Time.utc(2024, 2, 1))

      result = described_class.call(user).value!

      expect(result.count).to eq(1)
      expect(result.truncated).to be(true)
      expect(result.markers.first.lat).to eq(2.0) # newest survives
    end

    it "does not flag truncation when only a coordinate-less activity fills the sentinel row" do
      stub_const("#{described_class}::MAX_MARKERS", 1)
      processed_with_route(lats: [ 1.0, 1.1 ], lngs: [ 1.0, 1.1 ], started_at: Time.utc(2024, 2, 1))
      treadmill = create(:activity, :processed, user: user, started_at: Time.utc(2024, 1, 1))
      treadmill.create_activity_stream!(point_count: 0, data: { "lat" => [], "lng" => [] })

      result = described_class.call(user).value!

      expect(result.count).to eq(1)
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
      expect(described_class.call(user).value!.count).to eq(1)

      processed_with_route(lats: [ 44.0, 44.01 ], lngs: [ -121.0, -121.01 ], started_at: Time.utc(2024, 7, 1))
      expect(described_class.call(user).value!.count).to eq(2)
    end

    it "rebuilds after an activity is renamed (updated_at bumped) so pin titles stay fresh" do
      activity = processed_with_route(lats: [ 45.0, 45.01 ], lngs: [ -122.0, -122.01 ], title: "Old name")
      expect(described_class.call(user).value!.markers.first.title).to eq("Old name")

      activity.update!(title: "New name")
      expect(described_class.call(user).value!.markers.first.title).to eq("New name")
    end

    it "keys the cache per user (no cross-user bleed)" do
      processed_with_route(owner: create(:user), lats: [ 10.0, 10.1 ], lngs: [ 10.0, 10.1 ])
      processed_with_route(lats: [ 45.0, 45.01 ], lngs: [ -122.0, -122.01 ])

      result = described_class.call(user).value!
      expect(result.count).to eq(1)
      expect(result.markers.first.lat).to eq(45.0)
    end
  end
end
