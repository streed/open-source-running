# Public, read-only view of an activity someone shared via its secret link.
# Unauthenticated; the unguessable token is the only credential. The route's
# start and end are trimmed to the owner's privacy-zone radius so a shared map
# never reveals where they live or train from.
class SharedActivitiesController < ApplicationController
  skip_before_action :authenticate_user!
  # Public, read-only content stays reachable for everyone — including a
  # signed-in visitor who hasn't finished onboarding. Public controllers opt out
  # of both the auth filter and the onboarding gate.
  skip_before_action :require_onboarding

  def show
    # Public link: the unguessable token is the credential, there is no session
    # user to authorize against (audit D-1).
    skip_authorization
    @activity = Activity.processed_only.find_by!(share_token: params[:token])
    @stream = @activity.activity_stream
    @geojson = @stream&.masked_line_geojson(@activity.user.shared_route_mask_radius_meters)
  end
end
