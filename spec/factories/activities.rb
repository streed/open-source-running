FactoryBot.define do
  factory :activity do
    association :user
    activity_type { "run" }
    sequence(:title) { |n| "Test Run ##{n}" }
    status { :pending }

    trait :processed do
      status { :processed }
      started_at { Time.utc(2024, 6, 1, 13, 0, 0) }
      distance_meters { 1002.0 }
      moving_time_seconds { 300 }
      elapsed_time_seconds { 300 }
      elevation_gain_meters { 16.0 }
      elevation_loss_meters { 16.0 }
      average_speed_mps { 3.34 }
    end

    trait :with_gpx do
      after(:build) do |activity|
        activity.gpx_file.attach(
          io: File.open(Rails.root.join("spec/fixtures/files/sample_run.gpx")),
          filename: "sample_run.gpx",
          content_type: "application/gpx+xml"
        )
      end
    end
  end
end
