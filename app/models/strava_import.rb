# One run of importing a Strava "Download your data" archive. Holds the uploaded
# ZIP and the running tally the background job fills in. Thin per CLAUDE.md rule 5
# — the unzip/parse work lives in Imports::StravaBulkExport.
class StravaImport < ApplicationRecord
  belongs_to :user
  has_one_attached :archive

  enum :status, { pending: 0, processing: 1, processed: 2, failed: 3 }, default: :pending

  # Bulk exports of many years can be large; allow generous headroom.
  MAX_ARCHIVE_BYTES = 2.gigabytes
  ACCEPTED_TYPES = %w[application/zip application/x-zip-compressed application/octet-stream].freeze

  # Imports that haven't finished yet — used to surface an already-running import
  # instead of starting a second one.
  scope :in_progress, -> { where(status: %i[pending processing]) }

  validate :acceptable_archive

  before_create { self.public_id ||= SecureRandom.uuid }

  # Expose the non-sequential public_id (not the integer PK) in URLs.
  def to_param
    public_id
  end

  # Still being unzipped/imported (queued or actively processing).
  def running?
    pending? || processing?
  end

  def total_handled
    activities_created + activities_skipped + files_failed
  end

  # Percent of known files handled so far (0 until the job has counted them).
  def progress_percent
    return 0 unless files_total.positive?

    [ (total_handled * 100 / files_total), 100 ].min
  end

  private

  def acceptable_archive
    unless archive.attached?
      errors.add(:archive, "is required")
      return
    end

    errors.add(:archive, "must be under 2 GB") if archive.blob.byte_size > MAX_ARCHIVE_BYTES

    is_zip = archive.filename.to_s.downcase.end_with?(".zip") || archive.content_type.to_s.in?(ACCEPTED_TYPES)
    errors.add(:archive, "must be a .zip export from Strava") unless is_zip
  end
end
