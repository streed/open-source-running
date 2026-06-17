require "stringio"

module Activities
  # Builds an Activity from an imported file in any supported format and kicks
  # off the normal parsing pipeline. Shared by the provider webhook imports
  # (Garmin/Suunto) and the Strava bulk-export importer.
  #
  # Everything is normalized to a canonical GPX attachment, so the downstream
  # metrics + shade analysis are format-agnostic. Imports are deduped per
  # (user, provider, external_id).
  #
  #   Activities::CreateFromImport.call(user:, data:, format:, provider:, external_id:)
  #     #=> Success(activity) | Failure(:duplicate | :unsupported_format | reason)
  class CreateFromImport < ApplicationService
    PARSERS = { gpx: Gpx::Parser, tcx: Tcx::Parser, fit: Fit::Parser }.freeze
    # Imported title/description come from untrusted files (provider payloads,
    # Strava's activities.csv). Cap their length so a hostile file can't store an
    # unbounded blob via the import path (audit hardening).
    MAX_TITLE_LENGTH = 250
    MAX_DESCRIPTION_LENGTH = 5_000

    def initialize(user:, data:, format:, provider:, external_id:,
                   activity_type: nil, title: nil, description: nil, source_filename: nil)
      @user = user
      @data = data
      @format = format.to_sym
      @provider = provider.to_s
      @external_id = external_id.to_s
      @activity_type = activity_type
      @title = title
      @description = description
      @source_filename = source_filename
    end

    def call
      return Failure(:unsupported_format) unless PARSERS.key?(@format)
      return Failure(:blank_external_id) if @external_id.blank?
      return Failure(:duplicate) if duplicate?

      track = unwrap(PARSERS[@format].call(@data, filename: @source_filename)) { |r| return r }
      activity = build(track)

      case persist(activity)
      in :ok
        ParseActivityJob.perform_later(activity.id)
        Success(activity)
      in :duplicate then Failure(:duplicate)
      in :invalid then Failure(activity.errors.full_messages)
      end
    end

    private

    def duplicate?
      @user.activities.exists?(provider: @provider, external_id: @external_id)
    end

    def truncate_field(value, limit)
      return value if value.blank?

      value.to_s.truncate(limit, omission: "…")
    end

    def unwrap(result)
      case result
      in Dry::Monads::Result::Success(value) then value
      in Dry::Monads::Result::Failure(reason) then yield Failure(reason)
      end
    end

    def build(track)
      type = ActivityType.normalize(@activity_type.presence || track.activity_type)
      activity = @user.activities.new(
        provider: @provider,
        external_id: @external_id,
        activity_type: type,
        title: truncate_field(@title.presence || track.name, MAX_TITLE_LENGTH),
        description: truncate_field(@description.presence, MAX_DESCRIPTION_LENGTH),
        time_zone: @user.time_zone,
        source_filename: @source_filename,
        synced_from_provider_at: Time.current,
        status: :pending
      )
      activity.gpx_file.attach(
        io: StringIO.new(gpx_for(track)),
        filename: "#{@provider}-#{@external_id}.gpx",
        content_type: "application/gpx+xml"
      )
      activity
    end

    # GPX sources are attached verbatim (lossless); TCX/FIT are serialized to a
    # canonical GPX so the per-point series survives the round trip.
    def gpx_for(track)
      @format == :gpx ? @data : Gpx::Writer.call(track)
    end

    # A concurrent import racing past the duplicate? guard trips the DB unique
    # index — treat that as "already there" rather than a hard failure.
    def persist(activity)
      activity.save ? :ok : :invalid
    rescue ActiveRecord::RecordNotUnique
      :duplicate
    end
  end
end
