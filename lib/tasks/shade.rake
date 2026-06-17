namespace :shade do
  desc "Backfill time-weighted sun/shade exposure (sun_seconds/shade_seconds) on processed shade analyses that are missing it"
  task backfill_exposure: :environment do
    scope = ShadeAnalysis.processed.where(sun_seconds: nil)
    total = scope.count
    puts "Backfilling exposure for #{total} processed shade analyses…"

    recorded = 0
    skipped = 0
    scope.find_each do |analysis|
      case Shade::RecordExposure.call(analysis.activity)
      in Dry::Monads::Result::Success
        recorded += 1
      in Dry::Monads::Result::Failure(reason)
        skipped += 1
        warn "  activity ##{analysis.activity_id}: #{Array(reason).join(': ')}"
      end
    end

    puts "Done. recorded=#{recorded} skipped=#{skipped} (of #{total})"
  end
end
