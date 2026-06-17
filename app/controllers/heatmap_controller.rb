class HeatmapController < ApplicationController
  # Personal route heatmap — every processed activity overlaid on one map. The
  # service queries only `current_user`'s activities, so the data is inherently
  # scoped to the signed-in user.
  def show
    skip_authorization # scoped to current_user by Routes::Heatmap; no record to authorize (audit D-1)
    case Routes::Heatmap.call(current_user)
    in Dry::Monads::Result::Success(heatmap)
      @heatmap = heatmap
    end
  end
end
