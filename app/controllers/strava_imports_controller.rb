class StravaImportsController < ApplicationController
  # Every action reads/writes current_user.strava_imports (association-scoped),
  # so there's no cross-user record to authorize (audit D-1).
  before_action :skip_authorization

  def new
    if (running = current_running_import)
      redirect_to running, notice: "An import is already in progress." and return
    end

    @import = current_user.strava_imports.new
  end

  def create
    if (running = current_running_import)
      redirect_to running, notice: "An import is already in progress." and return
    end

    @import = current_user.strava_imports.new(import_params)

    if @import.save
      Imports::StravaBulkExportJob.perform_later(@import.id)
      redirect_to @import, notice: "Import started — we'll process your activities in the background."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def show
    @import = current_user.strava_imports.find_by!(public_id: params[:id])
  end

  private

  # The user's most recent still-running import, if any. Only one import runs at a
  # time, so this is what /new and /create surface instead of starting another.
  def current_running_import
    current_user.strava_imports.in_progress.order(created_at: :desc).first
  end

  def import_params
    params.require(:strava_import).permit(:archive)
  end
end
