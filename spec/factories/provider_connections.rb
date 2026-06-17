FactoryBot.define do
  # Named to avoid clashing with the model's own `provider_connection` lookups in
  # examples; it's just a persisted ProviderConnection.
  factory :provider_connection_values, class: "ProviderConnection" do
    association :user
    provider { "garmin" }
    sequence(:external_user_id) { |n| "ext-#{n}" }
    status { :connected }
  end
end
