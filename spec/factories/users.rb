FactoryBot.define do
  factory :user do
    sequence(:email) { |n| "user#{n}@example.com" }
    password { "password" }
    password_confirmation { "password" }
    name { Faker::Name.name }
    confirmed_at { Time.current }
    # Treat factory accounts as already past the post-signup onboarding gate, the
    # same way confirmed_at skips the email-confirmation gate, so request specs
    # reach the page under test. Use :needs_onboarding to exercise the gate.
    onboarded_at { Time.current }

    # `admin` is left to the model: the first account created on an empty users
    # table is promoted to admin (User#grant_admin_to_first_user), every later
    # one defaults to a regular user. Use the :admin trait to force admin on an
    # account that isn't the first.
    trait :admin do
      admin { true }
    end

    trait :unconfirmed do
      confirmed_at { nil }
    end

    # A brand-new sign-up that still has to complete onboarding.
    trait :needs_onboarding do
      onboarded_at { nil }
    end
  end
end
