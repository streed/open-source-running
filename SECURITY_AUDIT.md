# Security Audit — open-source-running (Umbra)

> **Remediation status (2026-06-17): all confirmed + disputed findings fixed.** Suite green
> (385 examples, 0 failures), `rubocop` clean, `brakeman` 0 warnings. Highlights: webhook
> shared-secret verification + SSRF redirect lockdown (`max_redirects: 0`), streaming/capped
> decompression + parser point caps, `after_action :verify_pundit_checks` (authz now fails
> loud), unique connected-external-account index, share-radius snapshot + HR-suppressed public
> splits, `force_ssl` default-on + CSP + Devise `:timeoutable`/`paranoid`, Rack::Attack
> throttles, health-endpoint redaction, and admin audit logging. The text below is the
> original audit snapshot; see `git log` for the per-finding fixes.

## Executive summary

Overall the codebase is built on sound, modern Rails security patterns: every authenticated controller scopes records through `current_user`, Pundit enforces ownership on the activity surfaces, secrets are encrypted at rest, OAuth uses state + PKCE, XML parsing disables network/external entities, and the public share surface is gated by an unguessable token. There is no live, unauthenticated cross-tenant data-read bypass.

The real risk concentrates in two areas: **the unauthenticated, unsigned provider-webhook ingestion path** (a forged-payload BOLA + a redirect-bypass SSRF, both reachable from the open internet on instances with Garmin/Suunto enabled), and **a family of in-worker decompression / unbounded-parse DoS vectors** reachable by any authenticated user. A handful of medium issues round it out (insecure-by-default cookies/TLS, a privacy-promise gap on shared pages, an info-leaking health endpoint).

Confirmed issues by corrected severity: **2 High, 7 Medium, 4 Low** (13 confirmed). Plus 3 disputed items requiring judgment and ~8 rejected/false-positive checks. The two Highs and several Mediums share a common root cause in the webhook path — fix webhook authenticity + bounded decompression and most of the high-severity surface closes at once.

---

## Confirmed findings (critical → low)

### HIGH-1 — Forged unauthenticated Garmin webhook → server-side SSRF via redirect-bypass of the host allowlist
**Class:** SSRF (+ webhook forgery). **Files:** `app/controllers/integrations/webhooks_controller.rb:6-24`, `app/services/integrations/garmin.rb:29,32,46-51`, `oauth2-2.0.22/lib/oauth2/client.rb:146-164,480-491`.

**Description.** `WebhooksController` is `ActionController::Base` with `skip_forgery_protection` and no Devise (verified, controller.rb:6-7); there is no HMAC/signature verification anywhere in the controller or adapters. Garmin's `fetch_activity` validates the attacker-supplied `callbackURL` **once** with `garmin_url?` (scheme==https, host `*.garmin.com`) at `garmin.rb:29`, then issues `token.get(download_ref)` at `garmin.rb:32`. The oauth2 2.0.22 client follows up to 5 redirects (`client.rb:146-164`, `max_redirects` default 5) and **never re-validates the redirect target** against the allowlist. `sanitize_redirect_options` strips the `Authorization` header cross-origin (`client.rb:480-491`) but does not abort the request.

**Exploit.** Attacker POSTs `/webhooks/garmin` (no auth/CSRF/signature) with `callbackURL=https://<garmin-open-redirect>?to=http://169.254.169.254/...` for a connected user's `userId`. The job runs in Sidekiq, the first hop passes `garmin_url?`, the 302 is followed to the internal target, and the GET fires from inside the trust boundary — blind SSRF / internal port-and-host scanning. The error string is captured in `mark_error!` (truncated to 500 chars), a weak oracle.

**Why High, not Critical.** The first hop must be a real `https://*.garmin.com` host, so the attacker needs an open-redirect on a genuine garmin.com property (a third-party precondition, not attacker-manufacturable — the regex is correctly anchored). The bearer token is **not** leaked (Authorization is dropped cross-origin). Requires `Integrations.enabled?(:garmin)` and a known/guessable connected `external_user_id`. Both lenses agreed on High after independently reading the installed gem.

**Remediation.** (1) Verify webhook authenticity (Garmin signed ping / shared secret stored encrypted in `Setting`, constant-time compare) before any DB lookup or fetch. (2) Disable redirect following for downloads (`max_redirects: 0`) or re-validate every hop and resolve the final IP, blocking RFC1918 / `127/8` / `::1` / `169.254/16` / `fc00::/7` (defeats DNS rebinding too). (3) Do not select a `ProviderConnection` from unauthenticated payload identifiers.

---

### HIGH-2 — Strava bulk-export: unbounded in-memory gzip/zip decompression (gzip-bomb worker OOM)
**Class:** DoS. **File:** `app/services/imports/strava_bulk_export.rb:158-161` (and `read_metadata` :170); cap enforced too late at `gpx/parser.rb:20`, `tcx/parser.rb:20`, `fit/parser.rb:21`.

**Description.** `read_entry` does `raw = entry.get_input_stream.read` then `Zlib.gunzip(raw)` for any `.gz` entry (verified, line 159-160) — no streaming, no byte cap, no ratio guard. `read_metadata` does `CSV.parse(entry.get_input_stream.read, …)` on `activities.csv` (line 170) with the same unbounded read. The only size guard is each parser's 25 MB `MAX_BYTES`, which runs **after** `read_entry` has already returned the fully-inflated String, so it cannot prevent the blow-up. rubyzip's `validate_entry_sizes` only guards the outer zip layer and (per both lenses' gem trace) does **not** apply to the streaming `get_input_stream.read` path used here. Empirically reproduced: a few-hundred-KB inner gzip / DEFLATE entry inflates to multiple GB while the archive stays well under the 2 GB `MAX_ARCHIVE_BYTES`.

**Exploit.** Any authenticated user POSTs a valid-looking `<2 GB` ZIP with `activities/*.gz` (or a highly-repetitive `activities.csv`) to `/strava_imports`; `StravaBulkExportJob` materializes GB-scale Strings in the shared Sidekiq worker (default concurrency 5), OOM/SIGKILL-ing the process and stalling all background processing (parsing, shade, imports) for every tenant.

**Note on severity dispute.** Both lenses confirmed the mechanism. The exploit lens rated High (single tiny upload kills the shared worker); the defense lens rated Medium (sequential iteration prevents inflated Strings from summing across entries, so peak ≈ one entry). **Adjudication: High.** A single crafted entry is sufficient to OOM the worker, the worker is shared infrastructure for all users, and one detail in the original framing (retry amplification) is wrong but does not lower impact — a kernel OOM SIGKILL kills co-resident jobs regardless.

**Remediation.** Replace `Zlib.gunzip(raw)` with a chunked `Zlib::GzipReader` that aborts past a hard cap (e.g. 25 MB); stream-parse `activities.csv` with `CSV.new(io).each` and abort past a row/byte cap; reject before reading if `entry.size` (declared uncompressed) exceeds a sane bound; cap total entry count and cumulative decompressed bytes; run the importer on a memory-bounded, isolated Sidekiq queue.

---

### MEDIUM-1 — BOLA: unsigned webhook routes imports into a victim's account via attacker-controlled `external_user_id`
**Class:** BOLA/IDOR. **File:** `app/controllers/integrations/webhooks_controller.rb:13-21`; chains to `import_activity.rb:20-23`, `create_from_import.rb:62`.

**Description.** The security-sensitive object — which `ProviderConnection`/user to act on — is chosen purely from the unauthenticated payload: `ProviderConnection.connected.find_by(provider:, external_user_id: event[:external_user_id])` (verified, line 14-16). `event[:external_user_id]` is `file["userId"]` from the raw JSON (Garmin) or `request.params["username"]` (Suunto). On a match, `ImportActivityJob` runs with the victim's encrypted OAuth token and writes the Activity into `@connection.user`'s account. This is the classic object-selection-from-untrusted-input BOLA. (Merges the two separately-filed "unauthenticated webhook" findings — same root cause as HIGH-1's auth gap.)

**Exploit.** Knowing/guessing a victim's Garmin `userId` or (more easily) Suunto `username`, an attacker forces unsolicited imports/syncs into the victim's account, amplifies provider-API calls under the victim's token, and can knock the victim's connection into `status: :error` (disrupting their legitimate auto-sync). No data is returned to the attacker (always `head :ok`), and Suunto/Garmin only return the victim's own provider data, which bounds it to integrity/availability harm.

**Remediation.** Same as HIGH-1 control #1: verify provider authenticity (signature/HMAC) before resolving any connection; never treat `external_user_id` as proof of origin. Throttle per `external_user_id`, not just per IP.

---

### MEDIUM-2 — Provider webhooks have no HMAC/signature verification (root-cause umbrella)
**Class:** Auth / webhook forgery. **File:** `webhooks_controller.rb:6-28`, `garmin.rb:13-25`, `suunto.rb:9-15`.

**Description.** This is the shared root cause behind HIGH-1, MEDIUM-1, and the webhook-amplification items below: a codebase-wide sweep finds **zero** signature/HMAC/shared-secret checks on the webhook path. The only gates are `Integrations.enabled?(provider)`, the `connected`-connection match, and Rack::Attack's 120/min/IP throttle. Listed separately because the remediation (add webhook authenticity verification) is a single control that simultaneously neutralizes the forgery, BOLA, job-amplification, and SSRF-entry vectors.

**Remediation.** Add per-provider signature verification (store the secret encrypted in `Setting` alongside the other provider secrets), reject mismatches with 401, and only then do the connection lookup and enqueue. Cap events processed per request (Garmin's `Array(payload["activityFiles"])` is currently uncapped, `garmin.rb:15`).

---

### MEDIUM-3 — Webhook response body buffered fully into memory before the size cap (memory-exhaustion DoS)
**Class:** DoS. **File:** `garmin.rb:32-33` (cap too late at `fit/parser.rb:13-22`); same shape at `suunto.rb:20-21`.

**Description.** `token.get(download_ref)` buffers the entire response into `response.body` (Faraday net_http default adapter, no streaming, no Content-Length cap, no read/open timeout configured on the integrations client — only the shade client sets a timeout). The 25 MB `MAX_BYTES` is checked only after the body is fully resident. Combined with HIGH-1's redirect bypass, the byte source can be off-Garmin.

**Note on dispute.** Exploit lens Medium, defense lens Low (the "fully attacker-chosen size" premise depends on the same garmin.com open-redirect precondition as HIGH-1). **Adjudication: Medium-leaning-Low** — the buffer-before-cap defect is real and in-path; impact is gated by the open-redirect precondition, so it travels with HIGH-1.

**Remediation.** Reject on Content-Length over the limit before reading; stream with a hard byte cap; set explicit open/read timeouts on the OAuth2/Faraday connection.

---

### MEDIUM-4 — Unbounded track-point count drives synchronous CPU/memory in the metrics worker (worker-exhaustion DoS)
**Class:** DoS. **Files:** `gpx/parser.rb:45-60` (no count cap), `metrics/calculator.rb:33-72,219-261`, `metrics/best_efforts.rb`.

**Description.** The only ingest limit is the 25 MB byte cap; `extract_points` builds one `Point` per `<trkpt>` with no count ceiling (verified across GPX/TCX/FIT). `Metrics::Calculator` runs O(n) over the full-resolution array (splits computed twice for km+mi), and for foot sports `BestEfforts` sweeps 14 distances — all synchronously inside `ParseActivityJob`. `MAX_STREAM_POINTS=2000` only downsamples the persisted stream, not the computation. Both lenses empirically measured ~8–19s of single-thread CPU per maximal 25 MB file (the Nokogiri DOM parse dominates; the defense lens measured higher than the original ~8s estimate). Reachable via direct upload, the free `reprocess` re-trigger, and fanned-out across the Strava zip path.

**Severity.** Both lenses confirmed Medium. Bounded (O(n), not quadratic; one-import-per-user guard limits the bulk amplification) but a handful of concurrent uploads pins all 5 default-queue workers and starves every tenant's parse/shade/import/token-refresh jobs.

**Remediation.** Enforce a point-count cap in each parser's `extract_points` (the codebase already does this in `Routes::Heatmap` — `MAX_POINTS_PER_ROUTE`/`MAX_TOTAL_POINTS` — apply the same pattern), or downsample the working arrays before `Calculator`/`BestEfforts` run. Give heavy parse/import jobs a bounded, isolated Sidekiq queue. Add a per-user upload/parse concurrency limit.

---

### MEDIUM-5 — Activity `reprocess` has no status guard or per-user throttle (job + shade-API amplification)
**Class:** DoS. **File:** `app/controllers/activities_controller.rb:59-63`; chains to `parse_activity_job.rb:12`.

**Description.** `reprocess` unconditionally calls `ParseActivityJob.perform_later` on every POST — no skip when already `:pending`/`:processing`, no cooldown, no debounce, no Sidekiq unique-job lock (no such gem in the Gemfile). Each run re-downloads the GPX, recomputes metrics, and (when shade is enabled) re-renders against the metered first-party shady.run API with no caching. The only limit is the global 300/5min per-IP Rack::Attack rule.

**Severity.** Both lenses confirmed Medium. Self-scoped to the attacker's own activities (no cross-tenant), but ~1 synchronous parse+shade-render/sec/IP, IP-rotatable, on the shared queue; shade-cost amplification is conditional on `Shade.enabled?`.

**Remediation.** Skip enqueue when already pending/processing; add a per-activity/per-user cooldown or a Sidekiq unique-job lock keyed on activity id; add a dedicated low Rack::Attack throttle for reprocess; only enqueue `ShadeAnalysisJob` when inputs changed.

---

### MEDIUM-6 — Session/remember-me cookies not `Secure` and TLS not enforced by default (insecure-by-default transport)
**Class:** Auth / session, transport. **File:** `config/environments/production.rb:36-37`.

**Description.** Both `assume_ssl` and `force_ssl` default to `"false"` (verified, lines 36-37). `ActionDispatch::SSL` — which sets HSTS, redirects HTTP→HTTPS, and flags cookies `Secure` — is only inserted when `force_ssl` is true. There is no `session_store.rb` and `config.rememberable_options` is left commented (`devise.rb:183`). On a TLS-terminating-proxy deploy where the operator did not also set `FORCE_SSL`/`ASSUME_SSL` (the documented happy path), the Devise session cookie, CSRF cookie, and 2-week remember-me cookie are sent without `Secure`. (Merges the two separately-filed cookie/TLS findings — same root cause.)

**Note on dispute.** Exploit lens Low (gated by operator misconfig + active MITM), defense lens Medium (multi-user defaults on; docs nudge operators into exactly the vulnerable state). **Adjudication: Medium.** It is insecure-by-default with no in-code fallback, the docs (README Railway instructions) tell operators to set only `ASSUME_SSL`, and a single MITM/SSL-strip yields a session hijack persistent up to 2 weeks. `assume_ssl` alone does **not** flag cookies Secure — only `force_ssl` inserts the middleware.

**Remediation.** Default `force_ssl` to true in production (let local self-hosters opt out), or independently set `config.rememberable_options = { secure: true }` and a secure session store; emit HSTS even when not redirecting; fail-fast or warn loudly when `APP_HOST` is https but SSL flags are off.

---

### MEDIUM-7 — Shared-activity page leaks per-split heart rate, elevation gain/loss, pace, and GAP for the privacy-masked start/end segments
**Class:** Info disclosure / privacy. **Files:** `app/views/shared_activities/show.html.erb:29`, `app/views/activities/_splits.html.erb:28,36,39-42`, `shared_activities_controller.rb:11`, `metrics/calculator.rb:223-286`.

**Description.** The unauthenticated shared view masks only the **map geometry** (verified, controller line 11 → `Privacy::RouteMask`) and advertises "the start and end of this route are hidden." It then renders the owner-facing `activities/splits` partial unconditionally with the full unmasked `@activity` (`show.html.erb:29`). That partial emits, for every split including the first and last, avg HR, per-segment elevation gain/loss, pace, and GAP — computed across the entire point stream starting at the very first GPS segment. So split #1 covers the masked start (near home) and the final split covers the masked end. No `share_hr`/`hide_hr` toggle exists. (Merges the separately-filed HR-only finding and the broader physiological/terrain finding — same root cause: the public view reuses the owner-facing partial with no public-context trimming.)

**Severity.** Both lenses confirmed. HR exposure is medium (sensitive health data published with no opt-out, contradicting the stated promise); the terrain/effort signature enables re-identification of the masked home location only with external DEM correlation (lower). **Net: Medium**, given the explicit, broken privacy promise on biometric data.

**Remediation.** Compute a separate masked split set for the public context: pass `public: true`/`mask_radius` into the partial and drop or aggregate the leading/trailing splits within the masked region; suppress HR by default on shared links (opt-in only). Do not reuse the owner-facing `@activity.splits` on the public surface. Update share copy to enumerate exactly what a viewer sees.

---

### LOW-1 — Unauthenticated `/up` leaks raw infrastructure exception messages
**Class:** Info disclosure. **File:** `app/controllers/health_controller.rb:9-10`.

**Description.** `#show` skips auth + setup, probes Postgres and Redis, and on failure renders `{ status: "error", error: e.message }` verbatim (verified, line 10). `consider_all_requests_local=false` does not help — the controller builds the body itself. On a DB/Redis outage, `PG::ConnectionBad`/`Redis::CannotConnectError` messages embed internal host/IP/port, DB name, and the DB username (`open_source_running`), e.g. `FATAL: password authentication failed for user "open_source_running"`.

**Severity.** Both lenses settled on Low: only triggers during an outage window, the DB username is a public/hardcoded value, and libpq/redis-rb omit the password — so it is internal-topology reconnaissance, not credential disclosure.

**Remediation.** Log `e.message` server-side; respond with a fixed `{ status: "error" }` + 503.

---

### LOW-2 — Session inactivity timeout disabled (`:timeoutable` absent); 2-week remember-me; no session-revocation surface
**Class:** Auth / session. **File:** `app/models/user.rb:4-6`.

**Description.** `:timeoutable` is omitted and `config.timeout_in` is commented, so a Warden session never expires from idleness; `rememberable` + default `remember_for = 2.weeks` means a stolen cookie persists. No self-service or admin "sign out all sessions" control (admin `unlock` lifts a lockable lock but does not revoke a live session).

**Severity.** Low (both lenses): not standalone-exploitable — it amplifies any cookie-theft primitive (e.g. MEDIUM-6). The defense lens correctly notes `expire_all_remember_me_on_sign_out = true` (`devise.rb:176`) does give a global remembered-session kill switch on sign-out, partially refuting the "no revocation" claim.

**Remediation.** Enable `:timeoutable` with a reasonable `timeout_in` for multi-user mode; make `remember_for` configurable/shorter; ensure password reset rotates remember tokens.

---

### LOW-3 — No Rack::Attack throttle on Devise resend-confirmation / resend-unlock (email flooding + enumeration)
**Class:** DoS / abuse. **File:** `config/initializers/rack_attack.rb:4-27`.

**Description.** `devise_for :users` mounts `POST /users/confirmation` and `POST /users/unlock` (User enables `:confirmable`/`:lockable`), both of which email an attacker-supplied address. Rack::Attack throttles sign-in, signup, and password-reset, but **not** these two — only the broad 300/5min rule applies. `Devise.paranoid` is left false, so responses differ for known vs unknown addresses (enumeration). Both lenses empirically confirmed unauthenticated resend + per-request email delivery.

**Severity.** Low: mail-bombing is conditional on `AppConfig.email_enabled?`; the global per-IP cap loosely bounds single-source volume.

**Remediation.** Add per-IP (and per-email) throttles mirroring the password-reset rule (5/hour) for `/users/confirmation` and `/users/unlock`; consider enabling `Devise.paranoid`.

---

### LOW-4 — No step-up re-auth on admin email-backend write → runtime password-reset-token capture via attacker SMTP host
**Class:** Auth (missing step-up). **File:** `app/controllers/admin/email_controller.rb:10-20`; pivot via `runtime_delivery_settings.rb:23-25`, `app_config.rb:98-108`.

**Description.** `Admin::EmailController#update` writes SMTP settings gated only by `require_admin` — no `current_password` / step-up (verified absent codebase-wide). `RuntimeDeliverySettings` rebinds `delivery_method(:smtp, AppConfig.smtp_settings)` on every outgoing message, so a changed `smtp_address` takes effect with no restart. A second, lower-trust admin (mintable via `Admin::Users#promote`) can point SMTP at a host they control and capture the next reset/confirmation token for any user, including co-admins.

**Severity.** Low (both lenses): requires an authenticated admin session (within the trust boundary), CSRF is intact (so not blind-CSRF), stored secrets are not exfiltratable (write-only password fields, blank=keep), and ENV-pinning neutralizes it entirely. It is a blast-radius / missing-defense-in-depth issue, only material on a multi-admin instance.

**Remediation.** Require step-up re-authentication (`current_password`) on the email/integrations writes and on user promote/demote/destroy; add a change notification + audit log when the mail backend changes; consider a dedicated owner role for mail-backend edits.

---

*(Latent / not currently exploitable — recorded for completeness, not counted in the severity totals:)*

- **CSV/spreadsheet formula injection (info).** Imported activity title/description (`create_from_import.rb:66-67`) are stored verbatim from attacker-controlled `activities.csv` with no formula-leading-character neutralization. Confirmed **no CSV/Excel/spreadsheet export sink exists anywhere** (no `to_csv`/`send_data`/xlsx gem/text-csv response), and views auto-escape — so there is no live exploit. Neutralize on import (or at any future export boundary) before adding any spreadsheet export.

---

## Disputed / needs judgment

### D-1 — No `after_action :verify_authorized` / `:verify_policy_scoped` (forgotten `authorize` fails open silently)
**File:** `app/controllers/application_controller.rb`. Both lenses verdict: **partial / Low.**

Both lenses confirmed the facts: Pundit is included and `Pundit::NotAuthorizedError` is rescued, but neither verify hook is registered (zero matches in app/, config/, spec/). Several data-touching actions (Dashboard, Heatmap, Profiles, StravaImports#new/create/show, Connections#index) have **no** `authorize` call and rely solely on `current_user`-scoped finders; the only non-scoped finder in the tree (`Admin::UsersController#set_user`) is double-protected by `require_admin` + `authorize [:admin, @user]`. So there is **no live IDOR today**.

**My adjudication:** Real systemic weakness, **Low / hardening**, not a present vulnerability. The disagreement is only about labeling, and both lenses already landed on Low. The compensating convention (always `current_user`-scoped) is the *only* thing preventing a future refactor to a non-scoped finder from silently becoming an IDOR, with zero CI/runtime signal. **Recommended action:** add `after_action :verify_authorized, except: :index` + `verify_policy_scoped, only: :index`, then explicitly `skip_*` on the genuinely public/singleton actions (SharedActivities, Health, Pages#home, Setup, Devise registrations, the admin Setting-singleton controllers). Add explicit `authorize`/`policy_scope` calls (or documented skips) to the scoped-only actions. This converts a routine omission into a loud test failure. Worth doing; not urgent.

### D-2 — Same external provider account linkable to multiple users → non-deterministic webhook routing (cross-user import)
**Files:** `complete_connection.rb:26-37`, `webhooks_controller.rb:14`, `db/schema.rb:128`, `provider_connection.rb:14`. Reported High; both lenses corrected to **Medium**.

Both lenses confirmed the structural defect: the `(provider, external_user_id)` index is **non-unique**, the only uniqueness rule is `uniqueness: { scope: :user_id }`, `CompleteConnection` never checks whether another user already owns the external account, and the webhook's `find_by` returns an arbitrary row on collision — so a victim's sync can be imported into a different user's account.

**My adjudication: Medium.** The original "high cross-user GPS leak" framing overstates it: the import re-fetches using the **recipient connection's own token**, and providers scope workouts to that token's account — so a misrouted webhook can only successfully pull data when both connections genuinely point at the *same* real provider account (shared/sold/family credential). `external_user_id` is not attacker-spoofable (it comes from an authenticated provider endpoint), so this is not a broad arbitrary-victim BOLA. It is a real integrity/availability defect (misattribution, the legitimate owner silently losing the activity) with an info-disclosure dimension bounded to genuinely-shared accounts. **Recommended action:** add a partial unique index on `(provider, external_user_id)` for connected rows + a matching validation; have `CompleteConnection` return `Failure(:already_linked)` when another user owns the account; in the webhook, treat multiple matches as an error and refuse rather than picking arbitrarily.

### D-3 — Privacy route-mask anchors on the GPS track's recorded first/last points, not the owner's true home
**File:** `app/services/privacy/route_mask.rb:38-49`. Both lenses verdict: **partial / Low.**

Both confirmed the code: masking trims a prefix/suffix within `radius` of the *recorded* endpoints, so it fails to hide (a) point-to-point routes that pass near home mid-route, (b) recordings where the GPS fix is acquired after leaving home (recorded start already outside the zone), and (c) the visible boundary vertex preserves the radial bearing toward the hidden anchor. This is the documented endpoint-trimming design, reachable on the unauthenticated shared page.

**My adjudication: Low — accept as a design limitation, fix the over-promise.** It is not a coding defect; the spec asserts this behavior. But the profile/share copy over-promises ("the map never reveals your home or usual start point"), which users will over-trust in exactly the edge cases above. **Recommended action:** (1) soften the user-facing copy to "the recorded start/end vicinity is trimmed"; (2) offer an explicit Strava-style privacy-zone *center coordinate* masked everywhere along the track, not just at the endpoints; (3) snap/round or omit the boundary vertex to drop the radial bearing. Related: `RRouteMask` treats `radius <= 0` as "show everything," reachable when the owner disables the toggle — that is the intended off-switch (D-3 sibling, info), but pair it with **snapshotting the effective radius at share-mint time** so disabling masking or shrinking the radius does not retroactively de-mask every already-distributed link (this state-transition gap was independently confirmed by both lenses as a real Medium-ish privacy regression — strongly recommend the snapshot fix).

---

## Rejected / false positives

Each was examined against source and dismissed:

- **`strava_imports#show` missing `authorize` = IDOR** — Safe today: `current_user.strava_imports.find_by!(public_id:)` is association-scoped + auth-required + UUID `public_id`; foreign id → 404. (Same root note as D-1; latent regression only.)
- **Admin config controllers lack a Pundit policy** — `require_admin` is an unskippable class-level `before_action` covering all four config controllers; the data is an ownerless global `Setting` singleton, so a role gate is the correct model. Confirmed clean.
- **Setup wizard force-sets `admin=true` on an unauthenticated path** — `admin` is not in strong params; `ensure_pending` + `AppConfig.setup_completed?` (true once any `User` exists) + a transactional re-check close the window permanently after the first account. First-run bootstrap by design.
- **OAuth callback CSRF skip / state / PKCE** (two separate filings) — `verify_authenticity_token` is skipped only on `:callback`; omniauth-oauth2 1.9.0 enforces session-bound `state` (constant-time compare, `provider_ignores_state` default false, not overridden), Garmin uses PKCE, the request phase is POST-only + CSRF-protected + signed-in-only, and linking binds to `current_user`. No bypass.
- **Webhook controller is CSRF-exempt** — Safe: the action derives all authority from the payload, holds no session/cookie authority, so there is nothing for CSRF to abuse. (The *payload-authenticity* problem is the real issue, captured under HIGH-1/MEDIUM-1/2.)
- **Garmin/Suunto download SSRF "verified clean"** — Garmin host allowlist + Suunto server-constructed URL are correct *for the initial hop*; the genuine residual (redirect re-validation) is escalated to **HIGH-1**, so the "clean" framing is superseded, not a standalone issue.
- **Uploaded photo content-type spoofable** — Largely false: ActiveStorage re-derives content_type from bytes via Marcel on attach, and photos are only ever served as a regenerated vips variant gated on `representable?` (never the raw blob), so no XSS/info-disclosure. Only residual is a low-impact, self-inflicted pixel-bomb on the owner's own view — worth a max-megapixel guard but not the reported class.
- **GPX/TCX internal entity expansion (XXE)** — `nonet` + NOENT-off blocks file/SSRF entities (verified empirically); libxml2's amplification guard blocks billion-laughs; output is HTML-escaped. Residual is a ~bounded oversized stored title; only gap is a missing `title` length validation.
- **OAuth `code`/`state` not in log filter** — Real that `code`/`state` aren't in `filter_parameters`, but Lograge removes the default Parameters log line, OmniAuth logs only static strings, Sentry PII is off, and `consider_all_requests_local=false` — so no shipped logging path emits them. Add `:code` to the filter as cheap hardening.
- **Rack::Attack counters per-process in-memory** — Premise wrong: Rails 8.1 defaults `cache_store` to `:file_store`, shared across forked Puma workers on one host, so single-host/clustered deploys throttle correctly; the bundled deploy is single-container. Residual only for true multi-node scaling without a shared cache — wire `Rack::Attack.cache.store` to the existing `REDIS_POOL` for that case.
- **`/up` not safelisted in Rack::Attack** — Real config-hygiene gap (no health-check safelist), but normal probe cadences (~10s) sit far under 300/5min and kubelet probes typically bypass per-IP ingress keying. Low/info; add `Rack::Attack.safelist('health'){ |r| r.path == '/up' }`.
- **`config.hosts` unset (DNS rebinding)** — Real that host-authorization is off, but mailer URLs use fixed `APP_HOST` (not the request Host), there is no shared cache to poison, and the only request-Host-derived URL is owner-self-rendered. Low; set `config.hosts << ENV.fetch("APP_HOST")` with a `/up` exclude.

---

## Defense-in-depth & hardening

Systemic, lower-priority improvements (several restate rejected/disputed items where the *control* is still worth adding):

1. **Add Pundit verify hooks** (D-1): `after_action :verify_authorized`/`:verify_policy_scoped` with explicit skips. Highest-leverage single hardening — turns every future forgotten `authorize` into a CI failure.
2. **Add a webhook signature/HMAC layer** (root cause of HIGH-1, MEDIUM-1/2/3): one control closes the forgery, BOLA, amplification, and SSRF-entry surface. Store the secret encrypted in `Setting`.
3. **Bound all decompression/parse at the HTTP and zip layers** (HIGH-2, MEDIUM-3/4): streaming reads with hard byte caps, point-count caps in parsers, declared-uncompressed-size pre-checks, entry-count caps. Apply the cap in `CreateFromImport`/parsers so it protects upload + zip + webhook funnels uniformly.
4. **Isolate heavy jobs**: dedicated, memory-bounded Sidekiq queue for parse/import so they cannot starve token-refresh/shade jobs on the shared `:default` queue (concurrency 5). Add a per-user upload/parse concurrency limit. Configure an RSS memory killer.
5. **Secure-by-default transport** (MEDIUM-6): default `force_ssl` on in production, emit HSTS, mark session + rememberable cookies `Secure`; fail-fast/warn on https-host-with-SSL-off.
6. **Enable a restrictive CSP** (currently fully commented out, no header emitted): `default_src :self`, `script_src :self` (Leaflet is vendored), `object_src :none`, `base_uri :self`, `frame_ancestors :self`, `img_src :self data: https:` for OSM tiles. No live XSS today (all output auto-escaped), but it is the missing last line of defense and adds clickjacking protection. Start report-only.
7. **Rack::Attack coverage**: add throttles for `/users/confirmation`, `/users/unlock`, and `/activities/:id/reprocess`; add a `/up` and trusted-internal safelist; wire the store to Redis (`REDIS_POOL`) for multi-node correctness; lower or per-`external_user_id` the webhook throttle.
8. **Session lifecycle** (LOW-2): enable `:timeoutable`, shorten/configure `remember_for`, expose a "sign out all sessions" control.
9. **Step-up re-auth + audit log** on sensitive admin writes (LOW-4): email/integration backend changes and user promote/demote/destroy.
10. **Health endpoint hygiene** (LOW-1): never echo `e.message`; log server-side only.
11. **Input neutralization on import**: prefix-escape formula-leading characters and add length caps on imported title/description; validate photo dimensions (max megapixels) before vips; add `:code` to the log filter.
12. **Privacy mask robustness** (D-3): snapshot the effective mask radius at share-mint time (prevent retroactive de-masking), offer an explicit privacy-zone center, drop the boundary-vertex bearing, and correct the over-promising share copy. Add a per-share/per-activity HR opt-in for the public splits (MEDIUM-7).

All file:line references above were spot-verified against the working tree at `/home/reed/code/personal/open-source-running`.
