class HeatmapController < ApplicationController
  # Personal route heatmap — every processed activity overlaid on one map. The
  # service queries only `current_user`'s activities, so the data is inherently
  # scoped to the signed-in user.
  def show
    case Routes::Heatmap.call(current_user)
    in Dry::Monads::Result::Success(heatmap)
      @heatmap = heatmap
    end
  end
end
