# Project status

2026-12-04 — Greenfield development preview. All runtime verification deferred to maintainer laptop.

| Milestone | Status |
| --- | --- |
| M0 | New main baseline initialized; native bootstrap script authored; toolchain, generated native platform files, dependency lockfile and builds pending local verification |
| M1 | Product direction confirmed; sanitized Swagger/OpenAPI or Postman missing |
| M2 | Provider shell/theme and locked-by-default demo entry implemented; production auth, network and encryption pending |
| M3 | Demo SQLite work session store and transactional outbox implemented; no server push/pull, scope security, retry, ID mapping or conflict resolution |
| M4 | Vehicle inventory and API integration pending |
| M5 | Scanner and manual identifier input implemented; device inventory, assignment, configuration and API integration pending |
| M6 | Initial local installation/maintenance notes and calibration capture, draft/resume, local completion implemented; structured checklists, SOP, diagnostics and server records pending |
| M7 | Initial home, activity and sync queue UI implemented; full app shell and field hardening pending |
| M8 | NOT STARTED |

No tests, analyzer, code generation or builds executed. No GitHub Actions. Preview uses plaintext isolated SQLite for synthetic data only. No production use. Explicit save is required; unsaved input may be lost on process death. Demo scanner records unverified identifiers. No real login, live telemetry, secure commands or synchronization.
