require "zip"
require "zlib"
require "csv"
require "stringio"

module Imports
  # Imports a Strava "Download your data" archive: an `activities.csv` index plus
  # an `activities/` folder of GPS files (GPX/TCX/FIT, usually gzipped). Each file
  # is normalized and imported through Activities::CreateFromImport, deduped per
  # (user, provider:"strava", external_id). Runs in the background via
  # Imports::StravaBulkExportJob.
  #
  #   Imports::StravaBulkExport.call(strava_import) #=> Success(import) | Failure(reason)
  class StravaBulkExport < ApplicationService
    PROVIDER = "strava".freeze
    ACTIVITY_ENTRY = %r{(?:\A|/)activities/[^/]+\z}
    EXT_FORMATS = { ".gpx" => :gpx, ".tcx" => :tcx, ".fit" => :fit }.freeze
    MAX_RECORDED_FAILURES = 100
    # Don't write a progress row for every single file (a big export is thousands
    # of files); persist at most this often so the polling page sees movement
    # without hammering the DB.
    PROGRESS_INTERVAL_SECONDS = 1.5

    def initialize(strava_import)
      @import = strava_import
      @created = 0
      @skipped = 0
      @failed = 0
      @failures = []
      @last_persisted_at = nil
    end

    def call
      return Failure(:no_archive) unless @import.archive.attached?

      process
      finalize
      Success(@import)
    rescue Zip::Error => e
      @import.update!(status: :failed, error_message: "Could not read the archive: #{e.message}")
      Failure([ :bad_archive, e.message ])
    end

    private

    def process
      @import.archive.open do |file|
        Zip::File.open(file.path) do |zip|
          metadata = read_metadata(zip)
          entries = zip.select { |entry| !entry.directory? && entry.name.match?(ACTIVITY_ENTRY) }
          start_processing(entries.size)

          entries.each do |entry|
            import_entry(entry, metadata)
            persist_progress
          end
        end
      end
    end

    # Publish the known total up front so the page can show "n of N" and a bar
    # while the import runs, then reset the tally in case this import is retried.
    def start_processing(total)
      @import.update!(
        status: :processing,
        files_total: total,
        activities_created: 0,
        activities_skipped: 0,
        files_failed: 0,
        failures: []
      )
      @last_persisted_at = monotonic_now
    end

    # Throttled write of the running tally so the show page reflects progress.
    def persist_progress(force: false)
      now = monotonic_now
      return unless force || (now - @last_persisted_at) >= PROGRESS_INTERVAL_SECONDS

      @import.update!(
        activities_created: @created,
        activities_skipped: @skipped,
        files_failed: @failed,
        failures: @failures
      )
      @last_persisted_at = now
    end

    def finalize
      @import.update!(
        status: :processed,
        activities_created: @created,
        activities_skipped: @skipped,
        files_failed: @failed,
        failures: @failures
      )
    end

    def monotonic_now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def import_entry(entry, metadata)
      inner_name = entry.name.sub(/\.gz\z/i, "")
      format = EXT_FORMATS[File.extname(inner_name).downcase]
      return record_failure(entry.name, "unsupported format") unless format

      data = read_entry(entry)
      meta = metadata[entry.name] || metadata[inner_name] || {}
      external_id = meta[:id].presence || File.basename(inner_name).split(".").first

      tally(
        Activities::CreateFromImport.call(
          user: @import.user, data: data, format: format,
          provider: PROVIDER, external_id: external_id,
          activity_type: meta[:type], title: meta[:name],
          description: meta[:description], source_filename: File.basename(entry.name)
        ),
        entry.name
      )
    rescue StandardError => e
      record_failure(entry.name, e.message)
    end

    def tally(result, name)
      case result
      in Dry::Monads::Result::Success then @created += 1
      in Dry::Monads::Result::Failure(:duplicate) then @skipped += 1
      in Dry::Monads::Result::Failure(reason) then record_failure(name, Array(reason).join(", "))
      end
    end

    def read_entry(entry)
      raw = entry.get_input_stream.read
      entry.name.match?(/\.gz\z/i) ? Zlib.gunzip(raw) : raw
    end

    # Build {csv_filename => {id:, type:, name:, description:}} from activities.csv
    # so we can use Strava's own activity type/name. Best-effort — the import
    # works without it (types fall back to each file's embedded sport).
    def read_metadata(zip)
      entry = zip.find { |e| !e.directory? && File.basename(e.name) == "activities.csv" }
      return {} unless entry

      CSV.parse(entry.get_input_stream.read, headers: true).each_with_object({}) do |row, map|
        filename = row["Filename"].presence
        next unless filename

        map[filename] = {
          id: row["Activity ID"].presence,
          type: row["Activity Type"].presence,
          name: row["Activity Name"].presence,
          description: row["Activity Description"].presence
        }
      end
    rescue CSV::MalformedCSVError
      {}
    end

    def record_failure(name, message)
      @failed += 1
      @failures << { "file" => name, "error" => message.to_s[0, 200] } if @failures.size < MAX_RECORDED_FAILURES
    end
  end
end
