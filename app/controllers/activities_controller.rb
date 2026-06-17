class ActivitiesController < ApplicationController
  PER_PAGE = 15

  before_action :set_activity, only: %i[show edit update destroy reprocess shadow_grid]

  def index
    scope = policy_scope(Activity).recent.includes(:shade_analysis)
    @page = [ params[:page].to_i, 1 ].max
    @total_pages = [ (scope.count.to_f / PER_PAGE).ceil, 1 ].max
    @activities = scope.offset((@page - 1) * PER_PAGE).limit(PER_PAGE)
  end

  def show
    authorize @activity
    @stream = @activity.activity_stream
    @shade = @activity.shade_analysis
  end

  # Serves shady.run's terrain horizon grid (stored gzipped) as JSON so the map
  # controller can animate the shadow across the day. Scoped to the owner via
  # set_activity; authorized like show.
  def shadow_grid
    authorize @activity, :show?
    analysis = @activity.shade_analysis
    return head :not_found unless analysis&.shadow_grid&.attached?

    response.headers["Cache-Control"] = "private, max-age=86400"
    send_data ActiveSupport::Gzip.decompress(analysis.shadow_grid.download),
              type: "application/json", disposition: "inline"
  end

  def new
    @activity = current_user.activities.new
    authorize @activity
  end

  def create
    @activity = current_user.activities.new(create_params)
    @activity.status = :pending
    authorize @activity

    if @activity.save
      ParseActivityJob.perform_later(@activity.id)
      redirect_to @activity, notice: "Activity uploaded — crunching the numbers…"
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    authorize @activity
  end

  def update
    authorize @activity

    if @activity.update(update_params)
      redirect_to @activity, notice: "Activity updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    authorize @activity
    @activity.destroy
    redirect_to activities_path, notice: "Activity deleted."
  end

  # Re-run parsing (and shade analysis) — handy after fixing a metric or adding
  # an API key. Skip when a run is already queued/underway — including while shade
  # analysis is still in flight after parsing — so repeated POSTs can't pile up
  # duplicate jobs (and re-hit the metered shade API); also throttled in
  # Rack::Attack (audit MEDIUM-5).
  def reprocess
    authorize @activity

    if @activity.pending? || @activity.processing? || @activity.shade_analysis&.pending?
      redirect_to @activity, notice: "This activity is already being processed."
    else
      @activity.update!(status: :pending)
      ParseActivityJob.perform_later(@activity.id)
      redirect_to @activity, notice: "Reprocessing this activity…"
    end
  end

  private

  def set_activity
    @activity = current_user.activities.find_by!(public_id: params[:id])
  end

  def create_params
    params.require(:activity).permit(:activity_type, :title, :description, :gpx_file, photos: [])
  end

  def update_params
    params.require(:activity).permit(:activity_type, :title, :description, photos: [])
  end
end
