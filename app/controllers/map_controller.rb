class MapController < ApplicationController
  # Map of every processed activity's start point — one clickable pin per
  # activity, linking back to it. The service queries only `current_user`'s
  # activities, so the data is inherently scoped to the signed-in user.
  def show
    skip_authorization # scoped to current_user by Routes::StartPoints; no record to authorize (audit D-1)
    case Routes::StartPoints.call(current_user)
    in Dry::Monads::Result::Success(start_points)
      @start_points = start_points
    end
  end
end
