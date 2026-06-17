require "rails_helper"

RSpec.describe Metrics::Formulas do
  describe ".haversine_distance" do
    it "computes ~100 m for a 0.0009 degree latitude step" do
      d = described_class.haversine_distance(45.5200, -122.68, 45.5209, -122.68)
      expect(d).to be_within(1.0).of(100.07)
    end

    it "is zero for identical points" do
      expect(described_class.haversine_distance(45.5, -122.6, 45.5, -122.6)).to eq(0.0)
    end
  end

  describe ".elevation_gain_loss" do
    it "accumulates only sustained changes past the threshold" do
      gain, loss = described_class.elevation_gain_loss([ 50, 52, 55, 60, 50 ], threshold: 2.5)
      expect(gain).to eq(10.0)
      expect(loss).to eq(10.0)
    end

    it "ignores sub-threshold noise" do
      gain, loss = described_class.elevation_gain_loss([ 100, 100.5, 99.8, 100.2 ], threshold: 2.5)
      expect(gain).to eq(0.0)
      expect(loss).to eq(0.0)
    end
  end

  describe "energy-cost models" do
    it "uses the documented flat costs at zero grade" do
      expect(described_class.minetti_cost(0)).to be_within(0.001).of(3.6)
      expect(described_class.minetti_walk_cost(0)).to be_within(0.001).of(2.5)
      expect(described_class.grade_adjustment(0)).to be_within(0.001).of(1.0)
    end

    it "makes uphill running cost more than flat" do
      expect(described_class.grade_adjustment(0.10)).to be > 1.0
    end

    it "clamps extreme gradients to the model's validity range" do
      expect(described_class.minetti_cost(5.0)).to eq(described_class.minetti_cost(0.45))
    end
  end

  describe ".cycling_power_watts" do
    it "is positive on the flat and clamps to zero when coasting downhill" do
      flat = described_class.cycling_power_watts(8.0, 0.0, 80)
      expect(flat).to be > 0
      expect(described_class.cycling_power_watts(8.0, -0.20, 80)).to eq(0.0)
    end
  end
end
