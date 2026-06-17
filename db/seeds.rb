# Idempotent seeds. Safe to run multiple times.
#
# No users (and no admin) are seeded on purpose. The first person to sign up
# becomes the admin and is taken through the first-run setup wizard
# (see SetupController and User#grant_admin_to_first_user). Seeding an account
# here would make a user exist before the wizard runs, which marks setup
# "complete" (AppConfig.setup_completed?) and hides the wizard entirely.

if Rails.env.development?
  # Development convenience only: give the first existing account a processed
  # sample activity so the dashboard isn't empty. This does nothing on a fresh
  # install — sign up first (which makes you the admin), then re-run `db:seed`.
  runner = User.first
  sample = Rails.root.join("spec/fixtures/files/sample_run.gpx")

  if runner && runner.activities.none? && File.exist?(sample)
    begin
      runner.update!(weight_kg: 70) if runner.weight_kg.blank?
      puts "Seeding a sample activity for #{runner.email}..."
      activity = runner.activities.create!(activity_type: "run", status: :pending)
      activity.gpx_file.attach(io: File.open(sample), filename: "sample_run.gpx", content_type: "application/gpx+xml")
      Activities::ImportGpx.call(activity)
      puts "  sample activity is now #{activity.reload.status}"
    rescue => e
      warn "  (skipped sample activity: #{e.message})"
    end
  end
end

puts "Done. Total users: #{User.count}"
