# Public, read-only view of an activity someone shared via its secret link.
# Unauthenticated; the unguessable token is the only credential. The route's
# start and end are trimmed to the owner's privacy-zone radius so a shared map
# never reveals where they live or train from.
class SharedActivitiesController < ApplicationController
  skip_before_action :authenticate_user!

  def show
    @activity = Activity.processed_only.find_by!(share_token: params[:token])
    @stream = @activity.activity_stream
    @geojson = @stream&.masked_line_geojson(@activity.user.shared_route_mask_radius_meters)
  end
end
