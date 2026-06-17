# Security Policy

## Reporting a vulnerability

Please **do not** open a public issue for security vulnerabilities.

Instead, report privately via GitHub's
[security advisory](https://docs.github.com/en/code-security/security-advisories/guidance-on-reporting-and-writing-information-about-vulnerabilities/privately-reporting-a-security-vulnerability)
feature ("Report a vulnerability" under the repository's **Security** tab), or
contact a maintainer directly.

We will acknowledge your report as quickly as we can and keep you updated on the
fix. Please give us a reasonable window to address the issue before any public
disclosure.

## Scope & notes

- This project handles personal location data (GPX tracks). Treat reports about
  data exposure, authorization bypass (one user reading another's activities),
  or SSRF/secret leakage as high priority.
- The shade integration sends GPX data to a third-party API (shady.run) only
  when explicitly enabled and configured. API keys are read from the
  environment and must never be committed.
- Dependencies are monitored with `bundler-audit` and `bin/importmap audit` in
  CI.
