module Imports
  # Thin wrapper (CLAUDE.md rule 6) so a large archive is unzipped and imported
  # off the request cycle.
  #
  # A bulk export downloads a large archive from storage and writes thousands of
  # rows, so a transient blip (storage hiccup, DB deadlock) shouldn't doom the
  # whole run — retry with backoff. A genuinely corrupt archive is caught inside
  # the service (marked failed, returned as a Failure, no raise) and so never
  # reaches this retry path. On any other error the service marks the import
  # failed before re-raising, so it never stays stuck in "processing".
  class StravaBulkExportJob < ApplicationJob
    queue_as :default

    # Bounded retry. The terminal block (run once attempts are exhausted) keeps
    # the failure from bubbling into the Sidekiq adapter's own 25-retry default,
    # which would re-run the whole heavy import dozens more times. The import is
    # already marked failed by the service on each raised attempt.
    retry_on StandardError, wait: :polynomially_longer, attempts: 5 do |job, error|
      Rails.logger.error(
        "StravaBulkExportJob gave up for import #{job.arguments.first}: " \
        "#{error.class}: #{error.message}"
      )
    end

    def perform(strava_import_id)
      import = StravaImport.find_by(id: strava_import_id)
      return unless import

      Imports::StravaBulkExport.call(import)
    end
  end
end
