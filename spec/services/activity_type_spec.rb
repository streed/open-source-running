require "rails_helper"

RSpec.describe ActivityType do
  describe ".normalize" do
    it "maps aliases and GPX type strings to canonical keys" do
      expect(described_class.normalize("running")).to eq("run")
      expect(described_class.normalize("Trail Run")).to eq("trail_run")
      expect(described_class.normalize("cycling")).to eq("ride")
      expect(described_class.normalize("MTB")).to eq("mountain_bike_ride")
    end

    it "falls back to the generic workout profile for unknown types" do
      expect(described_class.normalize("kitesurfing")).to eq("workout")
      expect(described_class.normalize(nil)).to eq("workout")
    end
  end

  describe ".for" do
    it "returns foot-sport conventions for runs" do
      run = described_class.for("run")
      expect(run).to be_pace
      expect(run).to be_foot
      expect(run).to be_applies_gap
      expect(run.cadence_kind).to eq(:steps)
      expect(run.calorie_model).to eq(:minetti_run)
    end

    it "returns wheel-sport conventions for rides" do
      ride = described_class.for("ride")
      expect(ride).to be_speed
      expect(ride).to be_wheel
      expect(ride).not_to be_applies_gap
      expect(ride.cadence_kind).to eq(:rpm)
    end

    it "hides calories for e-bikes (motor assist) and generic workouts" do
      expect(described_class.for("e_bike_ride")).not_to be_shows_calories
      expect(described_class.for("workout")).not_to be_shows_calories
    end
  end

  describe ".options" do
    it "excludes the generic workout fallback" do
      expect(described_class.options.map(&:last)).not_to include("workout")
      expect(described_class.options.map(&:last)).to include("run", "ride")
    end
  end
end
