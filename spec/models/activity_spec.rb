require "rails_helper"

RSpec.describe Activity do
  it { is_expected.to belong_to(:user) }
  it { is_expected.to have_one(:activity_stream).dependent(:destroy) }
  it { is_expected.to have_one(:shade_analysis).dependent(:destroy) }
  it { is_expected.to validate_presence_of(:activity_type) }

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
end
