class Activity < ApplicationRecord
  belongs_to :user
  has_one :activity_stream, dependent: :destroy
  has_one :shade_analysis, dependent: :destroy
  has_many :best_efforts, dependent: :destroy
  has_one_attached :gpx_file
  has_many_attached :photos

  enum :status, { pending: 0, processing: 1, processed: 2, failed: 3 }, default: :pending

  MAX_PHOTOS = 12
  MAX_PHOTO_BYTES = 15.megabytes
  ACCEPTED_PHOTO_TYPES = %w[image/png image/jpeg image/webp image/heic image/heif].freeze
  MAX_GPX_BYTES = 25.megabytes
  ACCEPTED_GPX_TYPES = %w[application/gpx+xml application/xml text/xml application/octet-stream].freeze

  validates :activity_type, presence: true
  validate :acceptable_photos
  validate :acceptable_gpx_file

  before_create { self.public_id ||= SecureRandom.uuid }

  scope :recent, -> { order(Arel.sql("started_at DESC NULLS LAST"), created_at: :desc) }
  scope :processed_only, -> { where(status: :processed) }
  scope :imported, -> { where.not(provider: nil) }

  # Expose the non-sequential public_id (not the integer PK) in URLs so activity
  # links aren't guessable or enumerable.
  def to_param
    public_id
  end

  # True for activities pulled in from a connected provider (vs manual upload).
  def from_provider?
    provider.present?
  end

  # A read-only public link is active while a token is present.
  def shared?
    share_token.present?
  end

  def share!
    unless shared?
      # Snapshot the mask radius in force right now, so later lowering the radius
      # (or disabling masking) can't retroactively de-mask links already shared
      # (audit D-3).
      update!(
        share_token: SecureRandom.urlsafe_base64(16),
        share_mask_radius_meters: user.shared_route_mask_radius_meters
      )
    end
    share_token
  end

  def unshare!
    update!(share_token: nil)
  end

  # Mask radius (m) to apply on THIS activity's public share link: the snapshot
  # taken when the link was minted, falling back to the owner's live setting for
  # links created before snapshots existed.
  def shared_mask_radius_meters
    share_mask_radius_meters || user.shared_route_mask_radius_meters
  end

  # Splits safe to show on a public share link: the leading/trailing splits that
  # fall within the masked start/end region are dropped so per-split terrain and
  # effort can't be used to locate the hidden home/start (audit MEDIUM-7). HR is
  # suppressed separately in the view.
  def public_splits(unit_key, radius_meters)
    rows = (splits || {})[unit_key] || []
    return rows if radius_meters.to_i <= 0 || activity_stream.nil? || rows.empty?

    hidden_start_m, hidden_end_m = activity_stream.masked_distance_bounds(radius_meters)
    return rows if hidden_start_m <= 0 && hidden_end_m <= 0

    total = rows.sum { |s| s["distance_m"].to_f }
    visible_end = total - hidden_end_m
    cum = 0.0
    rows.select do |s|
      start_m = cum
      cum += s["distance_m"].to_f
      cum > hidden_start_m && start_m < visible_end
    end
  end

  # Title shown in lists/headers, falling back to a generated label.
  def display_title
    title.presence || default_title
  end

  def default_title
    label = activity_type.to_s.titleize.presence || "Activity"
    return label unless started_at
    "#{label} on #{started_at_local.strftime('%b %-d, %Y')}"
  end

  # The zone an activity's clock times should be shown in: the zone it was
  # recorded in, falling back to the current request zone (and ultimately UTC)
  # for older rows saved before the time_zone column existed.
  def display_time_zone
    (ActiveSupport::TimeZone[time_zone.to_s] if time_zone.present?) || Time.zone
  end

  # Start time in the activity's own zone, so its date and clock time read as the
  # local time where the run happened — including on the public share page, which
  # has no signed-in viewer whose zone we could borrow.
  def started_at_local
    started_at&.in_time_zone(display_time_zone)
  end

  # Average pace derived from moving time so it matches what runners compare.
  def average_pace_seconds_per_km
    return nil unless distance_meters.to_f.positive? && moving_time_seconds.to_i.positive?

    moving_time_seconds / (distance_meters / 1000.0)
  end

  def heart_rate?
    average_heart_rate.present?
  end

  def cadence?
    average_cadence.present?
  end

  def shade_ready?
    shade_analysis&.processed?
  end

  private

  def acceptable_photos
    return unless photos.attached?

    errors.add(:photos, "are limited to #{MAX_PHOTOS} per activity") if photos.size > MAX_PHOTOS

    photos.each do |photo|
      errors.add(:photos, "must be PNG, JPEG, WebP, or HEIC") unless photo.content_type.in?(ACCEPTED_PHOTO_TYPES)
      errors.add(:photos, "must each be under 15 MB") if photo.blob.byte_size > MAX_PHOTO_BYTES
    end
  end

  def acceptable_gpx_file
    return unless gpx_file.attached?

    errors.add(:gpx_file, "must be under 25 MB") if gpx_file.blob.byte_size > MAX_GPX_BYTES

    acceptable = gpx_file.content_type.to_s.in?(ACCEPTED_GPX_TYPES) ||
                 gpx_file.filename.to_s.downcase.end_with?(".gpx")
    errors.add(:gpx_file, "must be a .gpx file") unless acceptable
  end
end
