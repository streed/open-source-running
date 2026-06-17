# CLAUDE.md

Guidance for Claude / AI agents working in this codebase. Read before writing code.

This is **open-source-running** (displayed as "Open Source Running") — a self-hostable, open-source
Strava-style tracker. Upload a GPX, get activity-type-aware metrics and shade
analysis. There are **no payments** — this is a free project.

## Stack

- Ruby on Rails 8, PostgreSQL, Redis
- **Sidekiq** + sidekiq-cron for background jobs (NOT Solid Queue)
- **Devise** for auth (single-user / multi-user via env), **Pundit** for authz
- **dry-monads** for service results; **value objects use `Data.define`** (fast,
  immutable, no coercion surprises) — NOT dry-struct, NOT OpenStruct
- **RSpec** + FactoryBot + WebMock + SimpleCov
- **Leaflet** (vendored, self-hosted) + OpenStreetMap tiles for maps; charts are
  dependency-free server-rendered **inline SVG** (`ChartsHelper`)
- Tailwind CSS v4 (`bin/rails tailwindcss:build`), importmap for JS
- Rack::Attack, Lograge, optional Sentry

There is **no Stripe / billing** anywhere — do not add it.

## Domain model

- `Activity` — belongs_to user; `has_one_attached :gpx_file`,
  `has_many_attached :photos`; summary columns; `status` enum
  (pending/processing/processed/failed); `has_one :activity_stream`,
  `has_one :shade_analysis`.
- `ActivityStream` — downsampled per-point series (jsonb parallel arrays) for
  charts/map.
- `ShadeAnalysis` — per-class shade counts + route GeoJSON from shady.run.
- `User` — Devise + profile (units, weight, HR, time zone); `admin` boolean.
- `Setting` — single-row store for branding, access policy, and (optionally)
  email, Garmin/Suunto OAuth, and shade-analysis credentials, set by the first-run
  wizard or the admin dashboard. Operator-tweakable values live here; secrets
  (SMTP/Resend keys, OAuth client secrets, Suunto subscription key, shade API key)
  are `encrypts`-ed at rest like provider tokens. Pure infra (DB, Redis, S3) stays
  in ENV. ENV always takes precedence over the stored value. Read through
  `AppConfig`, never directly.

## Architecture rules

1. **Service objects** in `app/services/` subclass `ApplicationService`, expose
   one `call`, and return `Dry::Monads` `Success(value)` / `Failure(reason)`.
   Never raise for expected failures. Pattern-match results in callers.
2. **`Metrics::Formulas`** is the single documented home for all math (haversine,
   elevation smoothing, Minetti run/walk energy cost, GAP, cycling power,
   calories). Changing how a number is computed happens here, with a spec.
3. **`ActivityType`** (`app/services/activity_type.rb`) is the per-type config
   registry: family (foot/wheel), pace-vs-speed, moving threshold, GPS speed cap,
   GAP applicability, cadence convention (steps doubled vs RPM), calorie model.
   Drive behaviour off this — don't hardcode `"run"`.
4. **Value objects use `Data.define`** (e.g. `Gpx::Point`, `Gpx::ParsedTrack`,
   `Metrics::Result`). No raw hashes across service boundaries; no OpenStruct.
5. **Models stay thin** — associations, scopes, validations, small display
   helpers. No third-party calls or multi-step orchestration in models.
6. **Jobs are thin wrappers** that find a record and call a service
   (`ParseActivityJob`, `ShadeAnalysisJob`).
7. **Authorization is Pundit** — controllers `authorize` records and
   `policy_scope` collections. Users only ever see their own activities.
8. **The shade integration is optional** — gated by `Shade.enabled?`, which
   resolves through `AppConfig` (ENV → admin dashboard `Setting` → default): on
   only when the toggle is set AND an API key resolves. Configurable from the
   admin dashboard (key stored encrypted) or pinned via `SHADE_ENABLED` +
   `SHADE_API_KEY` (ENV wins, renders read-only). It must degrade gracefully
   (analyses are "skipped"), and the API key is server-side only.
9. **Activity imports normalize to GPX.** Garmin/Suunto (OAuth + webhooks) and
   the Strava bulk-export importer all funnel through
   `Activities::CreateFromImport`, which parses any supported format
   (`Gpx`/`Tcx`/`Fit::Parser`), writes a canonical GPX (`Gpx::Writer`), and
   enqueues the normal `ParseActivityJob` pipeline. Imports are tagged with
   `provider` + `external_id` and deduped by a partial unique index. Provider
   integrations live in `app/services/integrations/` (a `Provider` registry +
   per-provider `Adapter`), are gated by `Integrations.enabled?(:garmin/:suunto)`
   like Shade, and store OAuth tokens via ActiveRecord encryption. OmniAuth is
   account-LINKING only — it never replaces Devise login.

## Testing rules

- RSpec, not Minitest. Cover Success and Failure branches.
- FactoryBot factories, not fixtures (GPX fixtures live in `spec/fixtures/files`).
- **Stub all external HTTP with WebMock — never hit the network.** The shade
  client is injected into `Shade::Analyze` as a double in specs.
- Jobs run on the `:test` ActiveJob adapter (no Redis needed in the suite).
- Run: `bundle exec rspec`, `bin/rubocop`, `bin/brakeman`.

## Configuration

All instance config is environment-driven (see `.env.example` and
`config/initializers/map.rb`), surfaced through `AppConfig`
and `Rails.application.config.x`. The same codebase serves the hosted instance
and self-hosters; never branch on a hosted-vs-self-hosted flag — branch on the
specific capability (multi-user, registration, shade enabled, email enabled).

- **Branding + access policy** (name, tagline, multi-user, registration, email
  confirmation) resolve through `AppConfig` with precedence **explicit ENV → DB
  `Setting` (set in the first-run wizard or admin dashboard) → hardcoded default**.
  Env-pinned values are `env_locked?` and shown read-only in the wizard/dashboard.
- **Email, Garmin/Suunto OAuth, and shade analysis** resolve through `AppConfig`
  with the same ENV → DB → default precedence and can be set from the admin
  dashboard (secrets stored encrypted). They are applied at runtime, not boot:
  `RuntimeDeliverySettings` (a mailer interceptor) picks the mail backend per
  message, OmniAuth resolves OAuth credentials per request via a `setup:` phase,
  and `Shade.enabled?`/`Shade.client` read `AppConfig` per call — so dashboard
  changes take effect without a restart. ENV still wins; an ENV-pinned section is
  read-only in the UI.
- **Shade analysis** is gated by `AppConfig.shade_enabled?` (`SHADE_ENABLED` +
  `SHADE_API_KEY` via ENV, or the toggle + key set on the dashboard). `api_url`
  (`SHADE_API_URL`) and `timeout` (`SHADE_TIMEOUT_SECONDS`) stay pure-ENV infra.
- **Email** is gated by `AppConfig.email_enabled?` (SMTP or Resend configured via
  ENV or DB, or `EMAIL_ENABLED`). When off, accounts auto-confirm and no mail is
  sent.
- **Storage** is env-driven (`STORAGE_SERVICE`): `local` disk for single-node, or
  `s3` (MinIO/R2/S3, fully env-configured in `config/storage.yml`) for any
  multi-process deploy so web + worker share uploads. `aws-sdk-s3` is `require:
  false` — loaded only when `s3` is selected.
- **First run** is gated by `AppConfig.setup_completed?`; `ApplicationController`'s
  `require_setup` forces the `SetupController` wizard until the first admin exists.

## Running things

```bash
bin/setup            # gems + db:prepare
bin/dev              # web + Tailwind watch + Sidekiq (Procfile.dev)
bundle exec rspec
docker compose up --build   # self-host (see README)
```
