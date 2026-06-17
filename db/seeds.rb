# Idempotent seeds. Safe to run multiple times.
# Credentials below were captured during `rails new` from template prompts.

require "faker"

def upsert_user!(email:, password:, name:, admin: false)
  user = User.find_or_initialize_by(email: email)
  user.password = password
  user.password_confirmation = password
  user.name = name
  user.admin = admin
  user.confirmed_at ||= Time.current if user.respond_to?(:confirmed_at)
  user.save!
  puts "  seeded #{user.admin? ? 'admin' : 'user '} #{user.email}"
  user
end

puts "Seeding users..."
upsert_user!(email: "admin@example.com", password: "password", name: "Admin User", admin: true)
upsert_user!(email: "user@example.com",  password: "password", name: "Regular User")

if Rails.env.development?
  3.times do
    upsert_user!(
      email: Faker::Internet.unique.email,
      password: "password",
      name: Faker::Name.name
    )
  end

  # Give the demo user a processed sample activity so the dashboard isn't empty.
  begin
    runner = User.find_by(email: "user@example.com")
    runner.update!(weight_kg: 70) if runner && runner.weight_kg.blank?

    sample = Rails.root.join("spec/fixtures/files/sample_run.gpx")
    if runner && runner.activities.none? && File.exist?(sample)
      puts "Seeding a sample activity..."
      activity = runner.activities.create!(activity_type: "run", status: :pending)
      activity.gpx_file.attach(io: File.open(sample), filename: "sample_run.gpx", content_type: "application/gpx+xml")
      Activities::ImportGpx.call(activity)
      puts "  sample activity is now #{activity.reload.status}"
    end
  rescue => e
    warn "  (skipped sample activity: #{e.message})"
  end
end

puts "Done. Total users: #{User.count}"
