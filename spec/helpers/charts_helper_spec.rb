require "rails_helper"

RSpec.describe ChartsHelper, type: :helper do
  describe "#svg_bar_chart" do
    it "renders a bar per value" do
      html = helper.svg_bar_chart([ 1.0, 2.0, 3.0 ])
      expect(html.scan("<rect").size).to eq(3)
    end

    it "shows a placeholder when there are no values" do
      expect(helper.svg_bar_chart([])).to include("—")
    end

    context "with labels" do
      it "adds a native <title> tooltip per column" do
        html = helper.svg_bar_chart([ 1.0, 2.0 ], labels: [ "Week of Jun 9 · 2.00 mi", "Week of Jun 16 · 4.00 mi" ])
        expect(html).to include("<title>Week of Jun 9 · 2.00 mi</title>")
        expect(html).to include("<title>Week of Jun 16 · 4.00 mi</title>")
      end

      it "keeps zero-distance weeks hoverable with a full-height hit area" do
        html = helper.svg_bar_chart([ 0.0, 2.0 ], labels: [ "Week of Jun 9 · —", "Week of Jun 16 · 4.00 mi" ])
        expect(html.scan("<title>").size).to eq(2)
        expect(html).to include("pointer-events:all")
      end
    end

    it "renders no tooltips without labels" do
      expect(helper.svg_bar_chart([ 1.0, 2.0 ])).not_to include("<title>")
    end
  end
end
