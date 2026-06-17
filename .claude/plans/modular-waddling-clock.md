# Plan: Garmin & Suunto auto-import integrations

## Context

Today the only way an activity enters Umbra is a manual GPX upload
(`ActivitiesController#create` → `ParseActivityJob` → `Activities::ImportGpx`).
We want users to **connect their Garmin Connect and Suunto accounts once** and
have new activities flow in automatically.

Key facts that shape the design (verified against the providers' docs):

- **Both APIs are OAuth 2.0 and partner-restricted** (Garmin Connect Developer
  Program; Suunto Apizone). So this is an **optional, operator-configured
  integration**, gated exactly like the existing Shade integration — a
  self-hoster without partner credentials simply leaves it disabled.
- **Both are push/webhook-based**: Garmin sends a ping (`userId` + a pull URL),
  Suunto POSTs `username` + `workoutid` on each new sync.
- **Both can return GPX** (Garmin activity files come as FIT/GPX/TCX; Suunto
  exports a workout's GPS track as GPX). This is the crux: **we reuse the entire
  existing `GPX → Activity → ParseActivityJob → ImportGpx → ShadeAnalysisJob`
  pipeline** — no FIT parser, no new metrics code. The integration's only job is
  to fetch a GPX and attach it to a new `Activity`.

Decisions (confirmed with the user): build **both providers** in one pass, using
**OmniAuth** (`omniauth-oauth2`) for the connect flow. OmniAuth's transitive
`oauth2` gem also gives us `OAuth2::AccessToken#refresh!` and authenticated GETs,
so token refresh and the GPX pull use the same library rather than hand-rolled
`Net::HTTP`.

**Caveat to flag:** end-to-end testing against the live APIs requires approved
partner credentials. The full suite is built and tested with WebMock + OmniAuth
mock auth (no network), matching the project's testing rules.

## Architecture

A provider-agnostic framework with two thin adapters. Mirrors existing patterns:
`ApplicationService` + `Dry::Monads` for services, `Data.define` value objects,
an `ActivityType`-style registry for per-provider config, `Shade`-style env
gating, and `ParseActivityJob`/`ShadeAnalysisJob`-style thin jobs.

```
Connect:   user → POST /auth/:provider (OmniAuth req phase, PKCE)
                → provider consent → GET /auth/:provider/callback
                → Integrations::Connections#callback
                → Integrations::CompleteConnection (upsert ProviderConnection, store tokens)
                → Integrations::BackfillJob (pull recent activities)

New activity (live):  provider webhook → Integrations::WebhooksController
                → look up ProviderConnection by (provider, external_user_id)
                → Integrations::ImportActivityJob(connection, external_id)
                → adapter.fetch_gpx → Integrations::ImportActivity
                → build Activity(provider:, external_id:), attach GPX, dedupe
                → ParseActivityJob (existing) → ShadeAnalysisJob (existing)
```

## Data model

**New migration — `create_provider_connections`:**
- `user:references`, `provider:string null:false`
- `external_user_id:string` (provider's user id / Suunto username — **plaintext**,
  used for webhook lookup; indexed)
- `access_token:text`, `refresh_token:text` — **encrypted via ActiveRecord
  encryption** (`encrypts` in the model; non-deterministic — never queried)
- `token_expires_at:datetime`, `scopes:string`
- `status:integer` (enum: connected/error/revoked), `error_message:text`
- `last_synced_at:datetime`
- unique index `[user_id, provider]`; index `[provider, external_user_id]`

**New migration — `add_provider_fields_to_activities`:**
- `provider:string`, `external_id:string`, `synced_from_provider_at:datetime`
- partial unique index `[user_id, provider, external_id]
  WHERE provider IS NOT NULL` (dedup; manual uploads keep `provider` NULL).
  Reuses the existing `source_filename` column.

**`ProviderConnection` model** (`app/models/provider_connection.rb`): thin per
CLAUDE.md rule 5 — `belongs_to :user`, `enum :provider`, `enum :status`,
`encrypts :access_token, :refresh_token`, validations, scopes, and small helpers
(`expired?`, `expiring_soon?`, `mark_synced!`). No HTTP here.

**`Activity`** (`app/models/activity.rb`): add `provider`/`external_id` to the
picture; add a `from_provider?` helper and a `scope :imported`. Dedup is enforced
by the DB index + a guard in `Integrations::ImportActivity`.

## Provider registry + adapters (`app/services/integrations/`)

- **`Integrations` module** (`app/services/integrations.rb`) — mirrors `Shade`:
  `config(provider)`, `enabled?(provider)` (`<PROVIDER>_ENABLED` + client
  id/secret present), `providers` (enabled list), `adapter(provider)`.
- **`Integrations::Provider`** — `Data.define` registry entry (key, label,
  omniauth strategy name, default scopes, oauth endpoints, api base, whether a
  subscription key is required). Analogous to `ActivityType::REGISTRY`.
- **Adapters** `Integrations::Garmin` and `Integrations::Suunto`, each a small
  object exposing the same interface (an `OAuth2::AccessToken` built from the
  connection's stored tokens is injected, so specs pass a double):
  - `webhook_events(request)` → `[{external_user_id:, external_id:}, ...]`
    (Garmin ping vs Suunto `username`/`workoutid` parsing lives here)
  - `fetch_gpx(connection, external_id)` → GPX string (authenticated GET; Suunto
    adds the `Ocp-Apim-Subscription-Key` header)
  - `list_recent(connection, since:)` → `[external_id, ...]` for backfill
  - `default_activity_type` (fed through existing `ActivityType.normalize`)

## OmniAuth wiring

- **Gems** (`Gemfile`): `omniauth`, `omniauth-oauth2`, and
  `omniauth-rails_csrf_protection` (forces POST + CSRF on the request phase — a
  security must). `oauth2` comes transitively.
- **Custom strategies** `lib/omniauth/strategies/garmin.rb` and
  `.../suunto.rb`, each subclassing `OmniAuth::Strategies::OAuth2` (community
  strategies are stale/absent). Garmin sets `option :pkce, true`.
- **`config/initializers/omniauth.rb`** — `OmniAuth::Builder` middleware
  registering only the **enabled** providers with credentials from
  `Integrations.config`; `OmniAuth.config.allowed_request_methods = [:post]`;
  a `before_request_phase`/setup guard so only a signed-in user can start a
  connect (account-linking, **not** "Sign in with Garmin" — Devise sign-in is
  untouched). Path prefix `/auth`.
- **ActiveRecord encryption** — `config/initializers/active_record_encryption.rb`
  sourcing keys from `AR_ENCRYPTION_*` env, falling back to keys derived from
  `SECRET_KEY_BASE` so self-hosters get encryption-at-rest with zero extra setup
  (documented). Required because tokens are stored.

## Controllers, routes, jobs, UI

**Controllers**
- `Integrations::ConnectionsController` (authenticated): `index` (the settings
  page), `callback` (handles `request.env["omniauth.auth"]` →
  `CompleteConnection`), `destroy` (disconnect → revoke best-effort + delete),
  `failure`. Uses Pundit per CLAUDE.md rule 7 (a `ProviderConnectionPolicy`;
  users only ever touch their own).
- `Integrations::WebhooksController` (**unauthenticated, CSRF-exempt** —
  `skip_before_action :authenticate_user!` + `skip_forgery_protection`, following
  `HealthController`): `garmin` and `suunto` actions. Verify provider enabled,
  parse via adapter, look up connection, enqueue `ImportActivityJob`, return 200
  fast. Disabled/unknown → 204/404 no-op.

**Routes** (`config/routes.rb`): OmniAuth callback `match
"/auth/:provider/callback", via: [:get, :post]`; `/auth/:provider/failure`;
`resources :connections` (index + destroy) under a `/settings/integrations` path;
`post "/webhooks/garmin"`, `post "/webhooks/suunto"`.

**Jobs** (`app/jobs/integrations/`, thin per rule 6):
- `ImportActivityJob(connection_id, external_id)` → `Integrations::ImportActivity`
- `BackfillJob(connection_id)` → enqueue an `ImportActivityJob` per recent id
- `RefreshTokensJob` (sidekiq-cron, added to `config/schedule.yml`) → refresh
  connections that are `expiring_soon?`; `retry_on` transient errors like
  `ShadeAnalysisJob` does.

**Services** (`ApplicationService` + monads, Success/Failure, never raise for
expected failures — rule 1; pattern-matched like `ParseActivityJob`):
- `Integrations::CompleteConnection.call(user:, auth:)` — upsert connection,
  enqueue backfill.
- `Integrations::ImportActivity.call(connection, external_id)` — dedupe guard →
  `adapter.fetch_gpx` → build `Activity` + attach GPX → `ParseActivityJob`.
  Returns `Success(activity)` / `Failure([reason, msg])` (same shape as
  `Shade::Analyze`).
- `Integrations::RefreshToken.call(connection)` — `refresh!`, persist, mark
  `revoked` on invalid-grant.

**UI**: `app/views/integrations/connections/index.html.erb` — a "Connected
accounts" card per **enabled** provider (connect/disconnect, last-sync time,
status), reusing the existing settings/`shared` styles. Add a nav/Settings link
next to `edit_profile_path` in `app/views/layouts/application.html.erb`. Strings
go under a new `integrations:` key in `config/locales/en.yml`.

**Hardening**: add a Rack::Attack throttle for `/webhooks/*` in
`config/initializers/rack_attack.rb` (the existing 300/5min `req/ip` rule already
covers it; add a dedicated higher-limit rule keyed on provider so bursts of real
syncs aren't blocked).

## Files (representative)

Create: `app/models/provider_connection.rb`,
`app/policies/provider_connection_policy.rb`,
`app/controllers/integrations/connections_controller.rb`,
`app/controllers/integrations/webhooks_controller.rb`,
`app/services/integrations.rb`, `app/services/integrations/provider.rb`,
`app/services/integrations/{garmin,suunto}.rb`,
`app/services/integrations/{complete_connection,import_activity,refresh_token}.rb`,
`app/jobs/integrations/{import_activity_job,backfill_job,refresh_tokens_job}.rb`,
`lib/omniauth/strategies/{garmin,suunto}.rb`,
`config/initializers/{integrations,omniauth,active_record_encryption}.rb`,
`app/views/integrations/connections/index.html.erb`, two migrations, and specs
mirroring `spec/services`, `spec/jobs`, `spec/requests`, `spec/models`,
`spec/factories`.

Modify: `Gemfile`/`Gemfile.lock`, `app/models/activity.rb`, `config/routes.rb`,
`config/schedule.yml`, `config/initializers/rack_attack.rb`,
`config/locales/en.yml`, `app/views/layouts/application.html.erb`,
`.env.example`, `README.md`, and a short integrations note in `CLAUDE.md`.

## Testing (per CLAUDE.md testing rules — RSpec, WebMock, no network)

- **Services**: `ImportActivity` Success / duplicate-skip / fetch-failure;
  `CompleteConnection`; `RefreshToken` success + revoked. Adapters get an
  injected `OAuth2::AccessToken` double; all HTTP stubbed with WebMock.
- **Adapters**: `webhook_events` parsing (Garmin ping vs Suunto payload),
  `fetch_gpx` (WebMock-stubbed, Suunto subscription header asserted).
- **Request specs**: OmniAuth `mock_auth` for callback → connection created +
  backfill enqueued; webhook POST → import job enqueued; disabled provider →
  no-op; unknown external user → no-op.
- **Jobs**: on the `:test` adapter (no Redis), assert delegation + dedup.
- **Model**: `ProviderConnection` validations, enums, `encrypts` round-trip,
  scopes.
- Use real GPX from `spec/fixtures/files` as the stubbed fetch response so the
  import flows straight into the existing `ImportGpx` pipeline.

## Verification (end-to-end, local)

1. `bundle install`; `bin/rails db:migrate`; `bundle exec rspec` green;
   `bin/rubocop` and `bin/brakeman` clean.
2. With the integration **disabled** (default env): confirm the settings page
   shows no providers, `/webhooks/*` no-op, and manual GPX upload still works
   (nothing regressed).
3. With fake creds + `GARMIN_ENABLED=true`/`SUUNTO_ENABLED=true`: the settings
   page shows Connect buttons; visiting `/auth/garmin` redirects to the provider
   authorize URL (proves strategy wiring) — full token exchange needs real
   partner creds.
4. Simulate a webhook: `POST /webhooks/suunto` with a sample payload while a
   connection row exists (seeded) and the adapter's `fetch_gpx` stubbed to a
   fixture GPX → assert a new processed `Activity` appears with `provider` set
   and dedupes on a second identical POST.
