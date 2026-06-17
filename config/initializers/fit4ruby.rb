require "fit4ruby"

# fit4ruby is a faithful but strict FIT decoder: it validates activity metadata
# and aborts the whole read on anything it considers malformed. Real-world FIT
# files — especially the years of device exports in a Strava bulk archive — trip
# these checks constantly even when the GPS track itself is perfectly usable. We
# only need the per-point series, so we relax two upstream behaviours here rather
# than letting otherwise-importable activities fail. Both patches are defensive
# and become no-ops if a future fit4ruby release fixes them.
module Fit4Ruby
  # Upstream bug (fit4ruby 3.13.0): FitMessageRecord#read calls
  # `field_description.full_field_name(fit_entity)`, passing the FitFileEntity,
  # but full_field_name expects the developer_data_ids Array and calls `.size`
  # on it — raising `NoMethodError: undefined method 'size' for FitFileEntity`
  # and aborting the read. It only bites files that carry developer/custom
  # fields (Connect IQ apps, third-party tools), which are common. Coerce the
  # entity to its developer_data_ids so the documented and buggy call sites agree.
  module FieldDescriptionEntityFix
    def full_field_name(developer_data_ids)
      if developer_data_ids.is_a?(Fit4Ruby::FitFileEntity)
        developer_data_ids = developer_data_ids.top_level_record.developer_data_ids
      end
      super
    end
  end
  FieldDescription.prepend(FieldDescriptionEntityFix)

  # After every record is parsed, fit4ruby runs Activity#check, which calls
  # Log.fatal (→ raises Fit4Ruby::Error) when the file lacks metadata such as
  # `total_timer_time` or a `device_info` section. Plenty of valid historical
  # activities omit these, so the check throws away an importable GPS track over
  # bookkeeping we never read. Downgrade the entity-level check to non-fatal: log
  # and carry on so `read` still returns the populated top-level record. Our
  # Fit::Parser remains the real gatekeeper — it rejects tracks with no points.
  module FitFileEntityLenientCheck
    def check
      super
    rescue Fit4Ruby::Error => e
      Fit4Ruby::Log.warn("Ignoring FIT validation error during import: #{e.message}")
      false
    end
  end
  FitFileEntity.prepend(FitFileEntityLenientCheck)
end
