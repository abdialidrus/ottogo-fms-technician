# Greenfield architecture

Confirmed: internal technicians; informal assignments; installation, maintenance and fuel calibration; full offline capture required. Offline server/device execution is not promised. The backend remains authoritative.

## Decisions
- Target (ADR-001, Checkpoint 024): FVM Flutter/Dart, feature-first modular Clean Architecture, BLoC/Cubit, Dio, GetIt/Injectable, go_router, native Result/Failure/UseCase, Material 3, native l10n, Drift with separately reviewed encryption. Existing Provider/ChangeNotifier and raw sqflite are legacy/demo implementation during staged migration only. See docs/ENGINEERING_STANDARD_ADOPTION.md.
- Native platform bootstrap is local-only; no CI workflow.
- Demo-only database is isolated from production. No login bypass in production; default application mode is locked until a real authenticated adapter exists.
- Work session completion and an immutable outbox snapshot are written in one transaction. The outbox is NOT a verified backend mutation contract; no dispatch implemented. No secure commands can be queued.
- Local calibration validation is provisional, not the authoritative sensor algorithm. Preserve raw readings and units.
- Real account/site scoping, encrypted data, secure storage and offline authorization are release blockers.
- Use stable local IDs, verified remote ID mapping, idempotency/reconciliation, version-aware updates and explicit conflict handling before enabling mutations.

## Backend contract gate
Obtain sanitized OpenAPI or Postman documentation. Confirm auth, profile/role scope, pagination, data download, vehicle/device payloads and update null semantics, assignment/replacement atomicity, calibration write/units/versioning, idempotency, duplicate lookup, remote IDs, version and deletion handling, operation-specific acknowledgement and reconciliation (dedicated diagnostics deferred; Secure Commands excluded). Do not invent paths or treat HTTP acceptance as physical execution.

## Responsive UI requirement
See docs/ADAPTIVE_UI.md. Portrait-first phone/tablet/iPad support is mandatory for every feature. Width-based layouts share domain/state; OS-level orientation lock is best-effort and requires native verification.

## Scope decision — Device Configuration excluded (2026-12-04)

User explicitly excludes Device Configuration from the Technician application. Do not implement device parameter editing, sensor/channel configuration, data-acquisition configuration, Teltonika configuration, or corresponding mutation endpoints/screens. Keep existing config/sensors response models as read-only context for authorized diagnostics and fuel calibration; their presence does not authorize configuration changes. Existing local work notes are documentation only, not device configuration execution. Review wording in future installation UI to avoid implying an in-app configuration action. Fuel calibration remains in scope; its exact read/write contracts and any separately necessary fuel-specific settings require explicit scope confirmation. Vehicle assignment and odometer sync remain within their previously approved scope and execution gates; no change to security, offline-first, phone/tablet portrait requirements or deferred local testing policy.

Preserve historical batch numbers for traceability: Batch 06 Device Configuration is excluded, not pending. Next active discovery is Batch 07 Fuel Calibration, followed by proposed Batch 08 Device Diagnostics & Maintenance, Batch 09 Secure Commands, and Batch 10 Offline Synchronization. Detailed scope of remaining discovery batches is not pre-approved. Five of nine retained batches have contract examples; this is discovery progress, not implementation completion.

## Current decision precedence
Checkpoint 024 adopts ADR-001. ESA-01–10 precede M10.2; prior roadmap paragraphs are historical. Batch 06 and 09 excluded, 08 deferred. No source migration performed at this checkpoint.

Checkpoint 039: shared work-kind presentation helper removes four shell back-imports; shared domain master failure mapping decouples staging features. Master adapter uses shared scoped read client. Legacy shared entities/parsers/demo storage retained intentionally until parity/consumer review. See ESA08_ARCHITECTURE_REVIEW.md. NOT TESTED.
