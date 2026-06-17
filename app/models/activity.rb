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

  scope :recent, -> { order(Arel.sql("started_at DESC NULLS LAST"), created_at: :desc) }
  scope :processed_only, -> { where(status: :processed) }
  scope :imported, -> { where.not(provider: nil) }

  # True for activities pulled in from a connected provider (vs manual upload).
  def from_provider?
    provider.present?
  end

  # A read-only public link is active while a token is present.
  def shared?
    share_token.present?
  end

  def share!
    update!(share_token: SecureRandom.urlsafe_base64(16)) unless shared?
    share_token
  end

  def unshare!
    update!(share_token: nil)
  end

  # Title shown in lists/headers, falling back to a generated label.
  def display_title
    title.presence || default_title
  end

  def default_title
    label = activity_type.to_s.titleize.presence || "Activity"
    return label unless started_at
    "#{label} on #{started_at.strftime('%b %-d, %Y')}"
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
