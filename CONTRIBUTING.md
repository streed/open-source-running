# Contributing

Thanks for your interest in improving this project! Contributions of all kinds
are welcome — bug reports, features, docs, and especially refinements to the
metric formulas.

## Getting set up

You need Ruby (see `.ruby-version`), PostgreSQL, and Redis. Then:

```bash
bin/setup            # installs gems and prepares the database
bin/dev              # runs web + Tailwind watcher + Sidekiq worker
```

Run the test suite and linters before opening a PR:

```bash
bundle exec rspec    # tests
bin/rubocop          # style (rubocop-rails-omakase)
bin/brakeman         # security static analysis
```

CI runs the same checks on every pull request.

## Architecture at a glance

- **Service objects** (`app/services/`) hold business logic and return
  `Dry::Monads` results (`Success` / `Failure`). Models and controllers stay thin.
- **`Metrics::Formulas`** is the single, documented home for all the math
  (distance, smoothing, Minetti energy cost, GAP, calories). Changes to how a
  number is computed belong here, with a spec.
- **`ActivityType`** is the per-type config registry (thresholds, calorie model,
  pace-vs-speed, GAP applicability, cadence convention).
- Background jobs are thin wrappers that call a service.
- External HTTP (shady.run) is **always stubbed in tests** (WebMock); never hit
  the network in the suite.

See `CLAUDE.md` for the full conventions.

## Pull requests

1. Fork and create a topic branch.
2. Keep changes focused; add or update specs.
3. Make sure `bundle exec rspec`, `bin/rubocop`, and `bin/brakeman` pass.
4. Sign off your commits (`git commit -s`) to certify the
   [Developer Certificate of Origin](https://developercertificate.org/).
5. Open a PR describing the change and the reasoning.

## Reporting bugs & requesting features

Use the issue templates. For metric accuracy issues, please include a sample GPX
(with any private location data trimmed) and what you expected vs. what you got.

By contributing you agree that your contributions are licensed under the
project's [AGPL-3.0](LICENSE) license.
