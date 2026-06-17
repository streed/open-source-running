# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and this project adheres
to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Initial release: GPX upload, parsing, and per-activity-type metrics
  (distance, moving/elapsed time, pace or speed, elevation gain/loss, splits,
  grade-adjusted pace, VAM, heart rate, cadence, calories).
- Activity types for foot sports (run, trail run, walk, hike) and wheel sports
  (ride, mountain bike, gravel, e-bike), with a safe generic fallback.
- Shade analysis for routes via the [shady.run](https://shady.run) API, with a
  shade-coloured route map.
- Dashboard with weekly/monthly/yearly/all-time totals and a 12-week trend.
- Route maps (Leaflet + OpenStreetMap), elevation/heart-rate charts, and splits.
- Photo uploads per activity.
- Devise authentication with single-user / multi-user modes and a registration
  toggle.
- One-command self-hosting via Docker Compose; environment-driven configuration.
