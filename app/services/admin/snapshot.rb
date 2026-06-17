require "sidekiq/api"

module Admin
  # Read-model for the admin overview: instance counts, optional-capability
  # status, and a live Sidekiq snapshot. Pure queries (no mutation), so it's a
  # plain object like Stats::Summary rather than an ApplicationService. The
  # Sidekiq section needs Redis and degrades to nil when it isn't reachable (e.g.
  # the test suite, or a worker that's down) so the page always renders.
  class Snapshot
    Capability = Data.define(:label, :enabled, :detail)
    Jobs = Data.define(:processes, :busy, :enqueued, :scheduled, :retries, :dead, :processed, :failed, :queues, :cron)
    CronJob = Data.define(:name, :cron, :last_enqueued_at, :enabled)

    def users_count = User.count
    def admins_count = User.where(admin: true).count
    def activities_count = Activity.count
    def processing_count = Activity.where(status: %i[pending processing]).count
    def failed_count = Activity.where(status: :failed).count
    def storage_bytes = ActiveStorage::Blob.sum(:byte_size)
    def storage_service = Rails.application.config.active_storage.service

    # Optional integrations, in the order they're shown. Each resolves through the
    # same capability gates the rest of the app branches on (never a
    # hosted-vs-self-hosted flag).
    def capabilities
      [
        Capability.new("Email delivery", AppConfig.email_enabled?,
                       AppConfig.email_enabled? ? "A mail backend is configured" : "No SMTP or Resend configured"),
        Capability.new("Shade analysis", Shade.enabled?,
                       Shade.enabled? ? "Connected to shady.run" : "Enable it and add an API key under Shade"),
        Capability.new("Garmin import", Integrations.enabled?(:garmin),
                       Integrations.enabled?(:garmin) ? "OAuth configured" : "Set GARMIN_CLIENT_ID and GARMIN_CLIENT_SECRET"),
        Capability.new("Suunto import", Integrations.enabled?(:suunto),
                       Integrations.enabled?(:suunto) ? "OAuth configured" : "Set SUUNTO_CLIENT_ID and SUUNTO_CLIENT_SECRET")
      ]
    end

    # A live Sidekiq snapshot, or nil when Redis can't be reached.
    def jobs
      stats = Sidekiq::Stats.new
      Jobs.new(
        processes: Sidekiq::ProcessSet.new.size,
        busy: Sidekiq::Workers.new.size,
        enqueued: stats.enqueued,
        scheduled: stats.scheduled_size,
        retries: stats.retry_size,
        dead: stats.dead_size,
        processed: stats.processed,
        failed: stats.failed,
        queues: stats.queues,
        cron: cron_jobs
      )
    rescue StandardError
      nil
    end

    private

    def cron_jobs
      return [] unless defined?(Sidekiq::Cron::Job)

      Sidekiq::Cron::Job.all.map do |job|
        CronJob.new(name: job.name, cron: job.cron, last_enqueued_at: job.last_enqueue_time, enabled: job.status == "enabled")
      end
    rescue StandardError
      []
    end
  end
end
