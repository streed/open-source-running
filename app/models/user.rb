class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :confirmable, :lockable, :trackable, :timeoutable,
         :recoverable, :rememberable, :validatable

  has_many :activities, dependent: :destroy
  has_many :provider_connections, dependent: :destroy
  has_many :strava_imports, dependent: :destroy
  has_many :best_efforts, dependent: :destroy

  # The first account on a fresh instance is always made an admin, so a freshly
  # installed instance can never be left with nobody able to administer it.
  before_create :grant_admin_to_first_user

  # Unless the operator requires email confirmation, accounts are usable
  # immediately (frictionless self-hosting without configuring SMTP).
  before_create :auto_confirm_unless_required

  enum :unit_preference, { metric: "metric", imperial: "imperial" }, default: "metric", validate: true

  # Must be a zone Rails can resolve: the per-request around_action wraps every
  # request in Time.use_zone(time_zone), which raises on an unrecognized name — so
  # an unchecked value here would brick the account on every page. Accept anything
  # ActiveSupport::TimeZone resolves (the curated Rails names the picker offers,
  # plus raw IANA identifiers), which is exactly the set Time.use_zone won't reject.
  validates :time_zone, presence: true
  validate :time_zone_is_recognized
  validates :weight_kg,
            numericality: { greater_than: 0, less_than: 1000 }, allow_nil: true
  validates :max_heart_rate, :resting_heart_rate,
            numericality: { only_integer: true, greater_than: 0, less_than: 300 }, allow_nil: true
  validates :threshold_pace_seconds,
            numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :privacy_zone_radius_meters,
            numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 5000 }

  # New sign-ups must hand over the profile data the metrics pipeline relies on
  # (weight for calories; max/resting HR for zones, effort and the Karvonen
  # model) before they can use the app. These presence checks fire only in the
  # :onboarding context — the OnboardingController saves with that context — so
  # normal profile edits and other saves still treat every field as optional and
  # keep degrading gracefully when one is missing. The numericality rules above
  # still apply in every context.
  with_options on: :onboarding do
    validates :weight_kg, presence: true
    validates :max_heart_rate, presence: true
    validates :resting_heart_rate, presence: true
  end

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

  # Whether the account has completed the post-signup onboarding step. Existing
  # accounts were stamped by the migration that added the column, so only new
  # sign-ups start out un-onboarded. See ApplicationController#require_onboarding.
  def onboarded?
    onboarded_at.present?
  end

  def imperial?
    unit_preference == "imperial"
  end

  private

  # When the users table is empty, whoever is being created becomes the admin —
  # however they got here (the setup wizard, the console, seeds). This only ever
  # promotes: once any account exists, later accounts keep the role they're given.
  # The setup wizard also sets admin explicitly; this makes that guarantee hold
  # for every other creation path too, so an instance always has an admin who can
  # finish/adjust configuration and reach the admin-only routes.
  def grant_admin_to_first_user
    self.admin = true unless self.class.exists?
  end

  def auto_confirm_unless_required
    return if AppConfig.require_email_confirmation?

    skip_confirmation! if respond_to?(:skip_confirmation!)
  end

  def time_zone_is_recognized
    return if time_zone.blank? # presence handles the blank case
    return if ActiveSupport::TimeZone[time_zone].present?

    errors.add(:time_zone, "is not a recognized time zone")
  end
end
