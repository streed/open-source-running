require "rails_helper"

# Regression coverage for config/initializers/fit4ruby.rb. Real Strava bulk
# exports contain years of FIT files that trip two fit4ruby (3.13.0) behaviours;
# the initializer patches both so the GPS track still imports. These specs
# exercise the patched fit4ruby objects directly (Fit::Parser stubs the decode).
RSpec.describe "fit4ruby import patches" do
  describe "FieldDescription#full_field_name" do
    # FitMessageRecord#read calls full_field_name(fit_entity), but the method
    # expects the developer_data_ids Array and calls `.size` on it — raising
    # NoMethodError on any file carrying developer/custom fields. The patch
    # coerces the entity to its developer_data_ids.
    it "accepts a FitFileEntity without raising, matching the Array form" do
      entity = Fit4Ruby::FitFileEntity.new
      entity.set_type("activity")
      developer = entity.top_level_record.new_developer_data_id
      developer.set("developer_data_index", 0)
      developer.set("application_id", Array.new(16) { 0xAB })

      via_entity = field_description.full_field_name(entity)
      via_array = field_description.full_field_name(entity.top_level_record.developer_data_ids)

      expect(via_entity).to eq(via_array)
      expect(via_entity).to eq("Ground_Time_ABABABABABABABABABABABABABABABAB")
    end

    def field_description
      Fit4Ruby::FieldDescription.new.tap do |fd|
        fd.set("developer_data_index", 0)
        fd.set("field_name", "Ground Time")
      end
    end
  end

  describe "FitFileEntity#check" do
    # Activity#check raises Fit4Ruby::Error (via Log.fatal) when metadata such as
    # total_timer_time is missing — discarding an otherwise-importable track. The
    # patch downgrades that to a logged, non-fatal result so `read` completes.
    it "downgrades a validation error to a non-fatal false instead of raising" do
      entity = Fit4Ruby::FitFileEntity.new
      entity.set_type("activity") # a bare Activity has no timestamp/total_timer_time

      result = nil
      expect { result = entity.check }.not_to raise_error
      expect(result).to be(false)
    end
  end
end
