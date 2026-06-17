module Imports
  # Thin wrapper (CLAUDE.md rule 6) so a large archive is unzipped and imported
  # off the request cycle.
  class StravaBulkExportJob < ApplicationJob
    queue_as :default

    def perform(strava_import_id)
      import = StravaImport.find_by(id: strava_import_id)
      return unless import

      Imports::StravaBulkExport.call(import)
    end
  end
end
