require "rails_helper"

RSpec.describe Activity do
  it { is_expected.to belong_to(:user) }
  it { is_expected.to have_one(:activity_stream).dependent(:destroy) }
  it { is_expected.to have_one(:shade_analysis).dependent(:destroy) }
  it { is_expected.to validate_presence_of(:activity_type) }

  describe "#to_param" do
    it "exposes a unique, non-sequential public_id rather than the integer id" do
      activity = create(:activity, user: create(:user))

      expect(activity.to_param).to eq(activity.public_id)
      expect(activity.to_param).not_to eq(activity.id.to_s)
      expect(activity.public_id).to match(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/)
    end

    it "assigns a distinct public_id to each activity on create" do
      first = create(:activity, user: create(:user))
      second = create(:activity, user: create(:user))

      expect(first.public_id).not_to eq(second.public_id)
    end
  end

  describe "#average_pace_seconds_per_km" do
    it "derives pace from moving time and distance" do
      activity = build(:activity, distance_meters: 1000, moving_time_seconds: 300)
      expect(activity.average_pace_seconds_per_km).to eq(300.0)
    end

    it "is nil without distance or time" do
      expect(build(:activity, distance_meters: 0, moving_time_seconds: 0).average_pace_seconds_per_km).to be_nil
    end
  end

  describe "#display_title" do
    it "uses the title when present" do
      expect(build(:activity, title: "Tempo").display_title).to eq("Tempo")
    end

    it "generates a label from the type and date otherwise" do
      activity = build(:activity, title: nil, activity_type: "run", started_at: Time.utc(2024, 6, 1, 13))
      expect(activity.display_title).to include("Run")
    end

    it "labels with the activity's local date, not the UTC date" do
      # 02:30 UTC is 21:30 the previous day in New York (UTC-5 in January).
      activity = build(:activity, title: nil, activity_type: "run",
                                  started_at: Time.utc(2026, 1, 15, 2, 30), time_zone: "America/New_York")
      expect(activity.default_title).to eq("Run on Jan 14, 2026")
    end
  end

  describe "#started_at_local" do
    it "renders the start time in the activity's own time zone" do
      activity = build(:activity, started_at: Time.utc(2026, 1, 15, 2, 30), time_zone: "America/New_York")

      local = activity.started_at_local
      expect(local.hour).to eq(21)
      expect(local.min).to eq(30)
      expect(local.to_date).to eq(Date.new(2026, 1, 14))
    end

    it "falls back to the current request zone when the activity has no stored zone" do
      activity = build(:activity, started_at: Time.utc(2026, 1, 15, 2, 30), time_zone: nil)

      Time.use_zone("America/New_York") do
        expect(activity.started_at_local.to_date).to eq(Date.new(2026, 1, 14))
      end
    end

    it "is nil when there is no start time" do
      expect(build(:activity, started_at: nil).started_at_local).to be_nil
    end
  end

  describe "photo validation" do
    let(:activity) { create(:activity, :processed, user: create(:user)) }

    it "accepts images" do
      activity.photos.attach(io: StringIO.new("png-bytes"), filename: "p.png", content_type: "image/png")
      expect(activity).to be_valid
    end

    it "rejects non-image attachments" do
      activity.photos.attach(io: StringIO.new("hello"), filename: "note.txt", content_type: "text/plain")
      expect(activity).not_to be_valid
      expect(activity.errors[:photos]).to be_present
    end
  end

  describe "gpx validation" do
    it "rejects a non-GPX upload" do
      activity = build(:activity, user: create(:user))
      activity.gpx_file.attach(io: StringIO.new("not gpx"), filename: "note.txt", content_type: "text/plain")
      expect(activity).not_to be_valid
      expect(activity.errors[:gpx_file]).to be_present
    end

    it "accepts a .gpx upload" do
      activity = build(:activity, user: create(:user))
      activity.gpx_file.attach(io: StringIO.new("<gpx/>"), filename: "run.gpx", content_type: "application/gpx+xml")
      expect(activity).to be_valid
    end
  end

  describe "share-link privacy" do
    let(:user) { create(:user, mask_shared_routes: true, privacy_zone_radius_meters: 150) }
    let(:activity) { create(:activity, :processed, user: user) }

    it "snapshots the effective mask radius when minting a link (audit D-3)" do
      activity.share!
      expect(activity.reload.share_mask_radius_meters).to eq(150)
    end

    it "keeps the snapshotted radius even after the owner lowers/disables masking" do
      activity.share!
      user.update!(mask_shared_routes: false)
      expect(activity.shared_mask_radius_meters).to eq(150) # already-shared link not retroactively de-masked
    end

    it "falls back to the live setting for a legacy share with no snapshot" do
      activity.update_columns(share_token: SecureRandom.hex(8), share_mask_radius_meters: nil)
      expect(activity.shared_mask_radius_meters).to eq(150)
    end

    describe "#public_splits" do
      let(:rows) { [ { "distance_m" => 1000, "index" => 1 }, { "distance_m" => 1000, "index" => 2 }, { "distance_m" => 1000, "index" => 3 } ] }
      let(:stream) { instance_double(ActivityStream, masked_distance_bounds: [ 1000, 1000 ]) }

      before do
        activity.update!(splits: { "km" => rows })
        allow(activity).to receive(:activity_stream).and_return(stream)
      end

      it "drops splits that fall within the masked start/end region (audit MEDIUM-7)" do
        expect(activity.public_splits("km", 150).map { |s| s["index"] }).to eq([ 2 ])
      end

      it "returns every split when masking is off" do
        expect(activity.public_splits("km", 0).size).to eq(3)
      end
    end
  end
end
