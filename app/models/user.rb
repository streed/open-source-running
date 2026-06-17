class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :confirmable, :lockable, :trackable,
         :recoverable, :rememberable, :validatable

  has_many :activities, dependent: :destroy
  has_many :provider_connections, dependent: :destroy
  has_many :strava_imports, dependent: :destroy
  has_many :best_efforts, dependent: :destroy

  # Unless the operator requires email confirmation, accounts are usable
  # immediately (frictionless self-hosting without configuring SMTP).
  before_create :auto_confirm_unless_required

  enum :unit_preference, { metric: "metric", imperial: "imperial" }, default: "metric", validate: true

  validates :time_zone, presence: true
  validates :weight_kg,
            numericality: { greater_than: 0, less_than: 1000 }, allow_nil: true
  validates :max_heart_rate, :resting_heart_rate,
            numericality: { only_integer: true, greater_than: 0, less_than: 300 }, allow_nil: true
  validates :threshold_pace_seconds,
            numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :privacy_zone_radius_meters,
            numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 5000 }

  # Radius (m) actually applied when masking a shared route. Zero when the owner
  # has turned start/end hiding off, which makes Privacy::RouteMask a no-op so
  # the full track is shown.
  def shared_route_mask_radius_meters
    mask_shared_routes? ? privacy_zone_radius_meters : 0
  end

  # Human-friendly name for headers/greetings.
  def display_name
    name.presence || email.to_s.split("@").first
  end

  def imperial?
    unit_preference == "imperial"
  end

  private

  def auto_confirm_unless_required
    return if AppConfig.require_email_confirmation?

    skip_confirmation! if respond_to?(:skip_confirmation!)
  end
end
