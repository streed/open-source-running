FactoryBot.define do
  factory :activity_stream do
    association :activity
    point_count { 3 }
    data do
      {
        "lat" => [ 45.0, 45.001, 45.002 ],
        "lng" => [ -122.0, -122.001, -122.002 ]
      }
    end
  end
end
