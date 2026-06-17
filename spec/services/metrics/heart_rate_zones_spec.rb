require "rails_helper"

RSpec.describe Metrics::HeartRateZones do
  describe "%HRmax model (no resting HR)" do
    subject(:zones) { described_class.new(max_hr: 200) }

    it "buckets heart rate by percentage of max HR" do
      expect(zones.zone_for(110)).to eq(0) # 55%
      expect(zones.zone_for(130)).to eq(1) # 65%
      expect(zones.zone_for(150)).to eq(2) # 75%
      expect(zones.zone_for(170)).to eq(3) # 85%
      expect(zones.zone_for(190)).to eq(4) # 95%
    end

    it "is nil below the Z1 floor and nil for nil HR" do
      expect(zones.zone_for(80)).to be_nil # 40%
      expect(zones.zone_for(nil)).to be_nil
    end

    it "reports the %HRmax model" do
      expect(zones.model).to eq("%HRmax")
      expect(zones.boundaries).to eq([ 100, 120, 140, 160, 180 ])
    end
  end

  describe "Karvonen model (resting HR set)" do
    subject(:zones) { described_class.new(max_hr: 200, resting_hr: 50) }

    it "uses heart-rate reserve for the boundaries" do
      # Z1 floor = 50 + 0.5*(200-50) = 125
      expect(zones.zone_for(120)).to be_nil
      expect(zones.zone_for(130)).to eq(0)
      expect(zones.model).to eq("Karvonen (HRR)")
    end
  end

  it "falls back to a default max HR when none is provided" do
    expect(described_class.new(max_hr: nil).boundaries.size).to eq(5)
  end
end
