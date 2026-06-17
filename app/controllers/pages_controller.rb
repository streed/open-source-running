class PagesController < ApplicationController
  skip_before_action :authenticate_user!, only: %i[home]
  # The landing page is public; like other public controllers it opts out of the
  # onboarding gate too (a signed-in visitor is sent to their dashboard anyway).
  skip_before_action :require_onboarding, only: %i[home]

  def home
    skip_authorization # public landing page (audit D-1)
    redirect_to dashboard_path if user_signed_in?
  end
end
