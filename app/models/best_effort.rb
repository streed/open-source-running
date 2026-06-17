class BestEffort < ApplicationRecord
  belongs_to :activity
  belongs_to :user

  validates :distance_meters, :distance_name, :elapsed_time_seconds, presence: true

  scope :for_distance, ->(meters) { where(distance_meters: meters) }
  scope :fastest_first, -> { order(:elapsed_time_seconds) }
  # Canonical ascending distance order for display.
  scope :by_distance, -> { order(:distance_meters) }

  def pace_seconds_per_km
    return nil unless distance_meters.positive?

    elapsed_time_seconds / (distance_meters / 1000.0)
  end

  # 1-based rank of this effort among the user's efforts at the same distance
  # (1 = a personal record).
  def rank
    @rank ||= user.best_efforts.for_distance(distance_meters)
                  .where(elapsed_time_seconds: ...elapsed_time_seconds).count + 1
  end

  def personal_record?
    rank == 1
  end

  def medal
    { 1 => :gold, 2 => :silver, 3 => :bronze }[rank]
  end
end
