class ShadeAnalysis < ApplicationRecord
  belongs_to :activity

  enum :status, { pending: 0, processed: 1, failed: 2, skipped: 3 }, default: :pending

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
