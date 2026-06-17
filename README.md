<h1 align="center">Open Source Running</h1>

<p align="center">
  <strong>Your runs, your data.</strong><br>
  An open-source, self-hostable home for your running stats — with shade analysis.
</p>

<p align="center">
  <a href="#quick-start-self-hosting">Self-host</a> ·
  <a href="#features">Features</a> ·
  <a href="#configuration">Configuration</a> ·
  <a href="#local-development">Develop</a> ·
  <a href="#contributing">Contribute</a>
</p>

---

Open Source Running turns the GPX files from your watch or
phone into the metrics you love — pace, splits, elevation, heart rate, calories —
computed correctly for each kind of activity. Its standout feature is **shade
analysis**: see how much of every route sits in sun, tree, or terrain shade,
powered by the [shady.run](https://shady.run) API.

It's a single Ruby on Rails app you can run for yourself with one command. Your
GPX files never leave your server. No ads, no lock-in, no subscription.

> [!NOTE]
> Screenshots go here once you've spun it up — the dashboard, an activity detail
> page with the shade-coloured route map, and the splits table.

## Features

- **GPX upload & parsing** — distance, moving/elapsed time, average & max
  pace/speed, elevation gain/loss, grade, per-km & per-mile splits, and a
  downsampled track for charts. Heart rate and cadence are read from Garmin
  `TrackPointExtension` when present.
- **Activity-type-aware metrics** — run, trail run, walk, hike, ride, mountain
  bike, gravel, e-bike (plus a safe generic fallback). Each type uses the right
  moving-time threshold, GPS-noise cap, calorie model, cadence convention
  (steps doubled vs. crank RPM), and shows pace *or* speed.
- **Grade-adjusted pace (GAP)** for foot sports, via the Minetti energy-cost
  model; **VAM** (vertical metres/hour) for climbs.
- **Calories** from published models — Minetti running/walking cost for foot
  sports, a rolling-resistance + gravity + drag physics model for cycling.
- **Shade analysis** — per-route sun/shade/tree/night breakdown and a
  shade-coloured route map, via shady.run (optional, off by default).
- **Maps & charts** — Leaflet + OpenStreetMap route maps, dependency-free SVG
  elevation and heart-rate charts, and a splits table.
- **Dashboard** — weekly / monthly / yearly / all-time totals and a 12-week trend.
- **Photos** per activity.
- **First-run setup wizard** — on first launch, configure the instance and
  create your admin account in the browser; signups lock after the first user in
  single-user mode.
- **Single-user or multi-user** — lock it to one account or open registration,
  via the wizard or environment variables. Frictionless by default (no email
  setup needed).

## Quick start (self-hosting)

You need [Docker](https://docs.docker.com/get-docker/) with Compose.

```bash
git clone https://github.com/streed/open-source-running.git
cd open-source-running
cp .env.example .env

# Generate a production secret and add it to .env as SECRET_KEY_BASE:
openssl rand -hex 64

docker compose up --build
```

Open <http://localhost:3000>. On first run you're taken to a short **setup
wizard** that configures the instance (name, single- vs multi-user, email
confirmation) and creates your **admin account**. After that, upload a GPX. The
web container migrates the database automatically on first boot, and the stack
includes a bundled **MinIO** object store (console at <http://localhost:9001>,
login `minioadmin` / `minioadmin`) so uploads are shared between the web and
worker containers.

To enable shade analysis, get an API key from [shady.run](https://shady.run) and
set `SHADE_ENABLED=true` and `SHADE_API_KEY=...` in `.env`.

To lock the instance to just you, choose **Just me** in the setup wizard (or set
`MULTI_USER_MODE=false`) — registration closes after your first account is created.

### Deploy to Railway

The repo ships [config-as-code](railway.json) for a full [Railway](https://railway.com)
deployment — a **web** service and a **Sidekiq worker** built from the same
`Dockerfile`, plus managed Postgres and Redis.

1. Create a project from this repo. Add the **PostgreSQL** and **Redis** plugins
   (they provide `DATABASE_URL` and `REDIS_URL`).
2. Create two services from the repo:
   - **web** — uses [`railway.json`](railway.json) (runs migrations via the
     pre-deploy command, then `rails server`, health-checked at `/up`).
   - **worker** — set its *Config-as-code path* to
     [`railway.worker.json`](railway.worker.json) (runs `bundle exec sidekiq`).
3. Provide **object storage** so both services share uploads — a Railway volume
   can only attach to one service, so local disk won't work. Use Cloudflare R2,
   AWS S3, or a MinIO service, then set `STORAGE_SERVICE=s3` and the `S3_*` vars.
4. Set the remaining env: `SECRET_KEY_BASE` (`bin/rails secret`), `APP_HOST`,
   `ASSUME_SSL=true` (Railway terminates TLS at the edge), and any email/shade vars.
   Both services need the same `DATABASE_URL`, `REDIS_URL`, `SECRET_KEY_BASE`, and
   `S3_*` — use Railway **shared variables** so they stay in sync.

Deploy the **web** service first (it runs the migration), then the worker. Visit
the URL to complete the first-run setup wizard.

## Configuration

Everything is environment-driven (full list in [`.env.example`](.env.example)).
The most common settings:

| Variable | Default | Purpose |
| --- | --- | --- |
| `APP_NAME` | `Open Source Running` | Branding shown in the UI |
| `SECRET_KEY_BASE` | — | **Required in production.** `bin/rails secret` |
| `MULTI_USER_MODE` | `true` | `false` locks to a single account |
| `REGISTRATION_ENABLED` | `true` | Allow new sign-ups |
| `REQUIRE_EMAIL_CONFIRMATION` | `false` | Require confirming email (needs email on) |
| `STORAGE_SERVICE` | `local` | `s3` for shared object storage (required multi-process) |
| `S3_*` | — | Bucket, region, keys, endpoint for `s3` storage |
| `SHADE_ENABLED` | `false` | Turn on shade analysis |
| `SHADE_API_KEY` | — | Your shady.run API key |
| `GARMIN_ENABLED` | `false` | Turn on Garmin Connect auto-import |
| `GARMIN_CLIENT_ID` / `GARMIN_CLIENT_SECRET` | — | Your Garmin OAuth app credentials |
| `SUUNTO_ENABLED` | `false` | Turn on Suunto auto-import |
| `SUUNTO_CLIENT_ID` / `SUUNTO_CLIENT_SECRET` | — | Your Suunto OAuth app credentials |
| `SUUNTO_SUBSCRIPTION_KEY` | — | Suunto Apizone subscription key |
| `MAP_TILE_URL` | OSM | Tile server URL (use your own for real traffic) |
| `FORCE_SSL` / `ASSUME_SSL` | `false` | Set behind a TLS proxy / edge |
| `MAIL_FROM` | `no-reply@localhost` | From address for outgoing mail |
| `SMTP_*` / `RESEND_API_KEY` | — | Turn email on; without either, email is off |

Settings marked configurable in the setup wizard (name, tagline, user mode,
registration, email confirmation) can be set either via these env vars **or** in
the wizard. An explicitly-set env var wins and shows as read-only in the wizard.

**Email is off until you configure SMTP or Resend.** While off, accounts are
usable immediately (auto-confirmed) and no notifications are sent — so you can
self-host with no mail infrastructure. Configure either backend to turn it on.

### Importing activities

Beyond manual GPX upload, activities can come in three ways (all under the
**Connections** page):

- **Strava bulk export** — always available, no configuration. Request your
  archive on Strava (*Settings → My Account → Download or Delete Your Account*)
  and upload the ZIP. GPX, TCX and FIT files are imported (gzipped or not),
  deduplicated, and run through the normal metrics + shade pipeline.
- **Garmin Connect** and **Suunto** — optional OAuth connections that import new
  activities automatically via each provider's push webhook. Both require
  **approved developer/partner access**; register an OAuth app with the provider,
  then set the credentials above and point its webhook at
  `/webhooks/garmin` or `/webhooks/suunto`. Disabled by default — a self-hoster
  without partner access simply leaves them off and uses upload / Strava import.

OAuth tokens are stored encrypted at rest (ActiveRecord encryption). Keys are
derived from `SECRET_KEY_BASE` by default; set `AR_ENCRYPTION_*` to manage them
independently (generate with `bin/rails db:encryption:init`).

## Local development

You need Ruby (see [`.ruby-version`](.ruby-version)), PostgreSQL, Redis, and Node
is **not** required (importmap + standalone Tailwind).

```bash
bin/setup            # install gems and prepare the database
bin/dev              # web + Tailwind watcher + Sidekiq worker
```

Then visit <http://localhost:3000>. Seeded dev logins are
`admin@example.com` / `password` and `user@example.com` / `password`.

### Tests & checks

```bash
bundle exec rspec    # full test suite (external HTTP is stubbed)
bin/rubocop          # style (rubocop-rails-omakase)
bin/brakeman         # security static analysis
```

CI runs the same on every pull request.

## Architecture

A conventional Rails app with a thin-model / service-object design:

- `app/services/gpx/` — Nokogiri-based GPX parser → immutable value objects.
- `app/services/metrics/` — `Formulas` (the documented math) and `Calculator`
  (type-aware orchestration) → a `Metrics::Result`.
- `app/services/activity_type.rb` — the per-activity-type config registry.
- `app/services/shade/` — the shady.run HTTP client and the `Analyze` service.
- `app/services/activities/import_gpx.rb` — parse → compute → persist.
- Background jobs (`ParseActivityJob`, `ShadeAnalysisJob`) are thin wrappers.

See [`CLAUDE.md`](CLAUDE.md) for the full conventions.

## Roadmap

Planned, not yet built: personal records (fastest 1k/5k/10k/half/full),
segments & leaderboards, DEM-corrected elevation, weather backfill, a social
feed, `.fit`/`.tcx` import, and a "plan a route" shade forecast.

## Contributing

Contributions are very welcome — see [`CONTRIBUTING.md`](CONTRIBUTING.md) and the
[Code of Conduct](CODE_OF_CONDUCT.md). Bug reports, features, and especially
refinements to the metric formulas are appreciated.

## Acknowledgements

- Shade analysis by [shady.run](https://shady.run).
- Maps © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors.
- Bootstrapped from the [streed/rails-starter](https://github.com/streed/rails-starter)
  template.

## License

[GNU AGPL-3.0](LICENSE). If you run a modified version as a network service, you
must make your source available to its users.
