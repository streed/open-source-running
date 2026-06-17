class ActivitiesController < ApplicationController
  PER_PAGE = 15

  before_action :set_activity, only: %i[show edit update destroy reprocess]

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
  # an API key.
  def reprocess
    authorize @activity
    ParseActivityJob.perform_later(@activity.id)
    redirect_to @activity, notice: "Reprocessing this activity…"
  end

  private

  def set_activity
    @activity = current_user.activities.find(params[:id])
  end

  def create_params
    params.require(:activity).permit(:activity_type, :title, :description, :gpx_file, photos: [])
  end

  def update_params
    params.require(:activity).permit(:activity_type, :title, :description, photos: [])
  end
end
