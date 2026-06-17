class AddExposureSecondsToShadeAnalyses < ActiveRecord::Migration[8.1]
  def change
    add_column :shade_analyses, :sun_seconds, :float
    add_column :shade_analyses, :shade_seconds, :float
  end
end
