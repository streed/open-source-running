class ShadeAnalysis < ApplicationRecord
  belongs_to :activity

  # The terrain horizon grid from shady.run (`shadow_grid`: bounds/nx/ny/
  # n_azimuths/horizons), stored gzipped because it can be ~1 MB and is only
  # needed by the animated shadow overlay — never on a normal page load. Served
  # to the browser via ActivitiesController#shadow_grid.
  has_one_attached :shadow_grid

  enum :status, { pending: 0, processed: 1, failed: 2, skipped: 3 }, default: :pending

  # The animated shadow overlay can render once we have a processed analysis AND
  # its terrain grid (older analyses predate grid storage until reprocessed).
  def shadow_overlay_ready?
    processed? && shadow_grid.attached?
  end

  # Classification labels returned by the shady.run API, in display order.
  CLASSIFICATIONS = %w[sun shaded tree night unknown].freeze

  # Colors used for the legend and the map overlay, keyed by classification.
  COLORS = {
    "sun" => "#f59e0b",
    "shaded" => "#3b82f6",
    "tree" => "#16a34a",
    "night" => "#6366f1",
    "unknown" => "#9ca3af"
  }.freeze

  def count_for(classification)
    counts[classification.to_s].to_i
  end

  def total_points
    pc = point_count.to_i
    pc.positive? ? pc : CLASSIFICATIONS.sum { |c| count_for(c) }
  end

  def percent_for(classification)
    total = total_points
    return 0.0 if total.zero?

    (count_for(classification) * 100.0 / total).round(1)
  end
end
