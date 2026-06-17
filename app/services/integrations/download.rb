module Integrations
  # The bytes of a single activity fetched from a provider, plus the format they
  # arrived in (:gpx, :tcx, :fit) so Activities::CreateFromImport can normalize.
  Download = Data.define(:format, :data)
end
