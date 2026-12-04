# Greenfield architecture

Confirmed: internal technicians; informal assignments; installation, maintenance and fuel calibration; full offline capture required. Offline server/device execution is not promised. The backend remains authoritative.

## Decisions
- Flutter, Dart, Provider/ChangeNotifier, domain contracts, SQLite with explicit transactions. Retain raw SQL initially; evaluate Drift when schema complexity warrants.
- Native platform bootstrap is local-only; no CI workflow.
- Demo-only database is isolated from production. No login bypass in production; default application mode is locked until a real authenticated adapter exists.
- Work session completion and an immutable outbox snapshot are written in one transaction. The outbox is NOT a verified backend mutation contract; no dispatch implemented. No secure commands can be queued.
- Local calibration validation is provisional, not the authoritative sensor algorithm. Preserve raw readings and units.
- Real account/site scoping, encrypted data, secure storage and offline authorization are release blockers.
- Use stable local IDs, verified remote ID mapping, idempotency/reconciliation, version-aware updates and explicit conflict handling before enabling mutations.

## Backend contract gate
Obtain sanitized OpenAPI or Postman documentation. Confirm auth, profile/role scope, pagination, data download, vehicle/device payloads and update null semantics, assignment/replacement atomicity, calibration write/units/versioning, idempotency, duplicate lookup, remote IDs, version and deletion handling, telemetry and secure command status. Do not invent paths or treat HTTP acceptance as physical execution.

## Responsive UI requirement
See docs/ADAPTIVE_UI.md. Portrait-first phone/tablet/iPad support is mandatory for every feature. Width-based layouts share domain/state; OS-level orientation lock is best-effort and requires native verification.
