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
    # A single archive entry that decompresses past our per-entry ceiling — a
    # gzip/zip bomb. Raised mid-read so we abort BEFORE materializing the whole
    # inflated string in the worker (audit HIGH-2). Caught per-entry and recorded
    # as a failure, not an OOM.
    class EntryTooLarge < StandardError; end
    # The archive declares more activity files than we'll process — an
    # entry-count bomb. A permanent failure (no retry), like a corrupt archive.
    class TooManyEntries < StandardError; end

    PROVIDER = "strava".freeze
    ACTIVITY_ENTRY = %r{(?:\A|/)activities/[^/]+\z}
    EXT_FORMATS = { ".gpx" => :gpx, ".tcx" => :tcx, ".fit" => :fit }.freeze
    # Decompress in bounded chunks and abort once a single entry exceeds this,
    # so a tiny gzip-bomb can't inflate to gigabytes in the shared Sidekiq worker.
    # Set just above the parsers' 25 MB cap so legitimate maximal files still flow
    # through and the parser is the thing that rejects merely-oversized ones.
    READ_CHUNK_BYTES = 256 * 1024
    MAX_ENTRY_BYTES = 32 * 1024 * 1024
    MAX_METADATA_BYTES = 32 * 1024 * 1024
    # A real Strava export tops out in the low thousands of files; anything past
    # this is an entry-count bomb, not a legitimate archive.
    MAX_ENTRIES = 50_000
    # Reasons that mean "nothing to import here" rather than "something broke" —
    # an already-imported activity or a GPS-less file (indoor/treadmill, or an
    # empty track). These are skipped, not counted as failures.
    SKIPPABLE_REASONS = %i[duplicate no_track_points].freeze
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
      # A corrupt/unreadable archive is permanent — record it and return a
      # Failure (don't raise) so the job won't pointlessly retry a broken ZIP.
      mark_failed!("Could not read the archive: #{e.message}")
      Failure([ :bad_archive, e.message ])
    rescue TooManyEntries => e
      # Permanent (entry-count bomb / not a real export) — don't retry.
      mark_failed!("Archive has too many files: #{e.message}")
      Failure([ :bad_archive, e.message ])
    rescue StandardError => e
      # Unexpected infrastructure error (storage download, DB, ...). Record it so
      # the import never hangs in "processing", then re-raise so the job retries.
      mark_failed!("Import failed: #{e.message}")
      raise
    end

    private

    def process
      @import.archive.open do |file|
        Zip::File.open(file.path) do |zip|
          metadata = read_metadata(zip)
          entries = zip.select { |entry| !entry.directory? && entry.name.match?(ACTIVITY_ENTRY) }
          raise TooManyEntries, "#{entries.size} activity files (max #{MAX_ENTRIES})" if entries.size > MAX_ENTRIES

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

    # Mark the run failed, preserving whatever tally we managed before the error
    # so a partially-completed import still shows its progress.
    def mark_failed!(message)
      @import.update!(
        status: :failed,
        error_message: message.to_s[0, 1000],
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
      in Dry::Monads::Result::Failure(reason) if SKIPPABLE_REASONS.include?(Array(reason).first)
        @skipped += 1
      in Dry::Monads::Result::Failure(reason) then record_failure(name, Array(reason).join(", "))
      end
    end

    # Read one entry, bounded. .gz entries are inflated through a streaming reader
    # that aborts past MAX_ENTRY_BYTES, so a gzip bomb can never fully materialize.
    # The declared (uncompressed) entry size is a cheap early reject for the zip
    # layer; the streaming caps are the real guard since that header can lie.
    def read_entry(entry)
      raise EntryTooLarge, entry.name if entry.size.to_i > MAX_ENTRY_BYTES

      if entry.name.match?(/\.gz\z/i)
        compressed = read_capped(entry.get_input_stream, MAX_ENTRY_BYTES, entry.name)
        gunzip_capped(compressed, MAX_ENTRY_BYTES, entry.name)
      else
        read_capped(entry.get_input_stream, MAX_ENTRY_BYTES, entry.name)
      end
    end

    # Read an IO in chunks, aborting once the accumulated bytes exceed `limit`.
    def read_capped(io, limit, name)
      buffer = +"".b
      while (chunk = io.read(READ_CHUNK_BYTES))
        buffer << chunk
        raise EntryTooLarge, name if buffer.bytesize > limit
      end
      buffer
    ensure
      io.close if io.respond_to?(:close)
    end

    # Gunzip in chunks so the inflated size is checked AS it grows, not after the
    # whole thing is in memory (which is what Zlib.gunzip would do).
    def gunzip_capped(data, limit, name)
      out = +"".b
      reader = Zlib::GzipReader.new(StringIO.new(data))
      while (chunk = reader.read(READ_CHUNK_BYTES))
        out << chunk
        raise EntryTooLarge, name if out.bytesize > limit
      end
      out
    ensure
      reader&.close
    end

    # Build {csv_filename => {id:, type:, name:, description:}} from activities.csv
    # so we can use Strava's own activity type/name. Best-effort — the import
    # works without it (types fall back to each file's embedded sport).
    def read_metadata(zip)
      entry = zip.find { |e| !e.directory? && File.basename(e.name) == "activities.csv" }
      return {} unless entry

      raw = read_capped(entry.get_input_stream, MAX_METADATA_BYTES, entry.name)
      CSV.parse(raw, headers: true).each_with_object({}) do |row, map|
        filename = row["Filename"].presence
        next unless filename

        map[filename] = {
          id: row["Activity ID"].presence,
          type: row["Activity Type"].presence,
          name: row["Activity Name"].presence,
          description: row["Activity Description"].presence
        }
      end
    rescue CSV::MalformedCSVError, EntryTooLarge
      # Metadata is best-effort; a malformed or oversized index just means the
      # import falls back to each file's embedded type/name.
      {}
    end

    def record_failure(name, message)
      @failed += 1
      @failures << { "file" => name, "error" => message.to_s[0, 200] } if @failures.size < MAX_RECORDED_FAILURES
    end
  end
end
