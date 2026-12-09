# M10.1 — Offline architecture audit and implementation plan

Date: 2026-12-04. Audited main at 90b7afff865d0b8cc40c4659993d908a47912672. Static source inspection only; no analyzer, test, build, API call or CI. Scope: approved Batches 01–05,07 and cross-cutting offline integration (10). Batch 06 and 09 excluded; 08 deferred. No arbitrary GPS commands, device configuration, vehicle/device creation, calibration master mutation or point deletion. Odometer sync remains a specific backend-owned operation.

## Findings at audit baseline (paths relative to root; line numbers at pinned commit)

| Priority | Evidence | Finding |
| --- | --- | --- |
| P0 | pubspec.yaml:13–14; lib/data/sqlite_work_repository.dart:20–49 | Plain sqflite demo DB; JSON body/payload; no operational encryption or account scope. |
| P0 | lib/domain/auth_session.dart:14–24,34–66; lib/domain/auth.dart:68–71; lib/data/secure_credential_vault.dart:7–13 | Preview clears token at startup; vault only save/delete. No durable profile, authorized offline lease or restore. |
| P0 | lib/main.dart:26–65 | Default locked; mutually exclusive auth preview and synthetic demo. No operational composition. |
| P0 | lib/domain/auth.dart:47–53; lib/domain/auth_session.dart:69–89 | Conservative module check and explicit profile refresh; actual technician keys, group access, expiry, offline revocation policy unknown. No shared session invalidation coordinator for all adapters. |
| P0 | lib/data/sqlite_work_repository.dart:38–44,104–119 | One unique outbox row per session containing local work JSON, not approved mutation payload. Cannot model multi-operation work or dependencies. |
| P0 | lib/data/sqlite_sync_store.dart:7–10,64–89; lib/domain/sync_operation.dart:97–106 | Dispatch disabled; generic transport not registered. Boolean release guard not sufficient for real authorization. |
| P1 | lib/data/sqlite_master_snapshot_store.dart:6–10,26–59 | Synthetic only, scoped composite key and transactional replace; plaintext payload. |
| P1 | lib/domain/vehicle_download.dart:36–41,73–97 | Store interface only; strict scope checks and staged download. |
| P1 | lib/domain/device_download.dart:4–18,47–56; lib/domain/gps_device.dart:94–106; lib/data/dio_device_remote.dart:52–58 | Candidate only; no terminal-page/total proof. Explicit active group policy may exclude ungrouped or cross-org stock; unassigned intersected with known IDs, not proof of all assignable devices. |
| P1 | lib/domain/fuel_calibration_repository.dart:5–12,38–57 | Store injected, no operational implementation. Detail and points separate reads; completeness and consistency not established. |
| P1 | lib/data/dio_assignment_history_remote.dart:9–25 | Requires trusted numeric-to-encoded mapping, not available in supplied examples. |
| P1 | lib/domain/master_download.dart:90–93; lib/domain/vehicle_download.dart:90–93; lib/domain/fuel_calibration_repository.dart:54–55 | Checks before/after await do not themselves make storage commit and session revocation atomic. Risk at logout/workspace switch. |
| P1 | lib/domain/sync_operation.dart:54–82; lib/data/sqlite_sync_store.dart:103–110 | Preserve unknown-outcome behavior; generic nonempty receipt not sufficient proof. Startup recovery requires exclusive dispatcher ownership. |
| P1 | lib/data/dio_auth_gateway.dart:14–21,58–78 | Good HTTPS/timeouts/no redirects; success 200 only, 201 POST points needs endpoint-specific acceptance. 401/403 handling must distinguish session invalidation from resource scope denial. |
| P2 | lib/presentation/work_editor.dart:79–95,132–166,224; lib/presentation/app.dart:94–147; lib/presentation/sync_center.dart:54–60 | Demo autosave, adaptive shell and sync status usable as foundation, not durable guarantee for every unsaved keystroke or live workflow. Remove configuration wording implying editing device settings. |
| P2 | tool/bootstrap_platforms.sh:5–41; pubspec.yaml:5–7 | No native project folders or pubspec.lock in baseline tree. Bootstrap generates templates locally; native encryption, backups, key storage, portrait preferences, signing and resolved dependencies need verification. |

Preserve Provider/ChangeNotifier, Dio, domain entities and parsers, scoped repositories, bounded pagination, immutable completed local record, local revision checks, attempt tokens and conservative unknown recovery. No wholesale architecture rewrite. No verification result inferred from existing tests.

## Target architecture (proposal)

Separate operational DB from synthetic demo DB; never migrate/dispatch demo data. Prefer an encrypted SQLite-compatible engine (SQLCipher candidate, not selected until dependency/native compatibility and licensing review). No plaintext fallback. Per API origin/account encrypted DB, random key in platform secure storage; workspace partitions inside DB include organization/group and effective entitlement epoch. Do not embed passwords, tokens, keys, raw command payloads in DB filenames, logs or outbox. Native backup/file protection and key loss/recovery policy must be verified on Android/iOS/iPadOS. Do not silently recreate unreadable stores or discard pending work. Lock/quarantine on logout or access revocation; account switch cannot expose old data. User-reviewed recovery/retention policy pending, never bypass auth to recover. No secret in test fixtures.

Operational session coordinator owns token, validated profile, scope generation, DB lifecycle, request cancellation and serialized storage publication. Recheck scope inside write ownership boundary; logout/revocation stops dispatch and hides data immediately. Online initial login and profile check required. Offline reopening only with explicit approved bounded lease, local unlock and scoped cached profile; no password cache, no permission inferred from connectivity failure or token alone. On 401 suspend online operations; on inactive/revoked lock, on resource-specific 403 block affected scope. Expiry, clock rollback, first-login and revocation behavior need policy; offline access cannot guarantee immediate revocation. Until policy confirmed, offline restore remains disabled. No new auth endpoint assumed.

Suggested operational schema (logical, not migration):
- account authorization snapshot: identity and verified entitlement metadata, policy epoch, checked-at and offline deadline; credential stored separately.
- workspace and dataset manifest: organization/group, fetched-at, completeness/coverage, generation, source contract version; staged atomic publication.
- master data, vehicle, GPS, calibration master/points snapshots; retain identifiers and nullable fields; avoid unrelated PII. GPS candidates explicitly incomplete until proven. Calibration preview points not definitive.
- work sessions and draft revisions, original snapshot reference and local working copy, measurement capture timestamp, local save state; preserve immutable original baseline while refreshing current cache.
- operation outbox: independent operation ID, work ID, origin/account/workspace/epoch, typed kind and schema version, target IDs, expected state, immutable request intent, state/attempt token, timestamps and safe acknowledgement evidence. Many operations per work; dependency edges, unique operation identity, transaction with local completion. No generic URL or arbitrary commands.
- conflict/reconciliation evidence: scoped baseline/latest/intent, reviewed outcome, known server IDs/receipts, audit timestamp. Keep pending drafts and unknown outcomes recoverable, distinguish physical completion, local commit, server acknowledgement and device execution.

Refresh: scoped staged download, validate identities and pagination, commit generation atomically, preserve prior snapshot on failure. Partial/unknown inventory explicitly labelled; absence never proves nonexistence or available assignment. Local search exact IDs, ambiguous selection requires review. User-selected site/workspace prefetch prior to field work; no invented global synchronization endpoint. Sync Center displays dataset coverage/freshness, local completion, blocked operations and actionable review. Local autosave must await durable commit at explicit save/complete; process death may lose unsaved input, not acknowledged data.

## Operation safety matrix

| Approved operation | Local work | Release conditions before real dispatch |
| --- | --- | --- |
| PUT meter; POST hourmeter/odometer calibrate | Record observed value and time, original target and baseline | Required/optional fields and PUT semantics, measurement time vs server time, concurrent changes, idempotency or attributable reconciliation. Do not assume PUT side-effect-free. |
| POST attach-device | Record intended vehicle and GPS, expected assignment | Server atomic exclusivity and permission, authoritative eligibility incl ungrouped GPS, safe duplicate handling/receipt. |
| POST detach-device | Record expected attached GPS | Endpoint has no expected-device body in example; server conditional detach or equivalent verified protection needed; pre-read alone insufficient. |
| Replacement | Record old/new devices | No atomic replace endpoint documented; separate detach/attach can partially succeed. Stop on unknown/conflict; no automatic compensating mutation. |
| POST sync-odometer | Record request intent only | Fresh target/value, backend dispatch status, operation attribution and retry behavior. HTTP 200/queued not physical execution. No direct SMS/provider calls. |
| POST fuel points | Durable new point local IDs and measurements | Append/bulk semantics, max size, atomicity, duplicate and idempotency behavior, exact returned ID mapping; 201 only as acknowledgement candidate, reconcile. |
| PUT fuel point | Durable original point and correction | Verified point/master identity, write conflict protection, numeric precision and authoritative result. No active toggle or delete. |

One in-flight operation per coordinated dispatcher initially; do not claim dependent operation until prerequisite confirmed and applicable state revalidated. Re-evaluate permissions on reconnect. Ambiguous error, lost response, crash after claim or invalid acknowledgement => unknownOutcome, no replay without definitive evidence. Bounded retry only when adapter proves not applied or verified idempotency contract permits safe replay. No generic automatic background dispatch in initial release; explicit reviewed foreground synchronization proposed. No automatic release on connectivity alone.

## Minimal backend/business questions before corresponding gates

1. Actual TECHNICIAN /auth/me (sanitized), permitted module keys, cross-organization/group rules, GPS without group and unassigned visibility; no use of superadmin as proof of technician access.
2. Offline access window, local unlock policy, token expiry/revocation, logout/account change with unsynced work. User and backend policy, not necessarily extra endpoint.
3. GPS list terminal/completeness semantics; unassigned scope; calibration point collection completeness and reliable numeric/encoded history mapping.
4. For each approved mutation: idempotency key or attributable operation ID/receipt, atomicity, conflict preconditions, authoritative readback and failure semantics (including queued SMS).
5. Meter observation time semantics and fuel validation (decimal precision, duplicate points, limits, activation impact). If unsupported, local recording remains usable but dispatch remains gated. No need to request all Swagger groups.

## Ordered execution and acceptance gates

| Milestone | Output / observable completion (future local verification) |
| --- | --- |
| M10.1 | Audit, architecture plan, release gates recorded; docs only. |
| M10.2 | Choose encrypted engine after compatibility review; isolated operational storage/key lifecycle/schema; wrong key and missing key fail closed; no plaintext fallback; migration rollback and demo isolation. |
| M10.3 | Session coordinator, scoped authorization policy and lifecycle; account/scope change blocks late writes, offline restore only approved lease; first login online. |
| M10.4 | Operational master storage and atomic staged refresh; previous generation survives failure. |
| M10.5 | Vehicle cache and explicitly incomplete GPS candidate storage/coverage; scoped local search and QR resolution; no cross-scope leakage. |
| M10.6 | Calibration snapshot plus point draft persistence; compare original/latest; recovery without losing committed edits. |
| M10.7 | Durable operational work records and local completion independent of dispatch; separate from demo. |
| M10.8 | Typed multi-operation outbox, dependency graph, durable claims and reconciliation state; no unsafe release. |
| M10.9 | Operation-specific transport only for verified gates, with remaining operations blocked; no speculative endpoints. |
| M10.10 | Conflict/unknown reconciliation with attribution; no blind retry or destructive rollback. |
| M10.11 | Operational Sync Center with actionable states, coverage/freshness and explicit foreground review. |
| M11 | Integrate operational navigation, screens and session ownership; phone/tablet portrait; no excluded features. Vertical slices may be wired earlier once safe. |
| M12–13 | Static review, local build/test instructions and fixtures; user executes all tests locally. No claim of acceptance until results. |

M10.2–M10.3 are prerequisites for real data persistence; parallel contract discovery may proceed. Required local test matrix: wrong/missing key, DB rollback and interrupted writes, logout races, two account/workspace isolation, offline expiry, partial download, duplicate scans, recovery after app kill, dependent operations, 401/403/429/timeout, ambiguous mutation outcomes, responsive portrait and accessibility. Native integration tests and real staging smoke tests require separately authorized controlled fixtures; no GitHub Actions.

## Checkpoint 024 supersession note
This audit describes its pinned historical baseline. ADR-001 (ENGINEERING_STANDARD_ADOPTION.md) supersedes the recommendation to preserve Provider and raw SQL for operational storage. Use BLoC/Cubit and Drift with separately reviewed encrypted engine. Insert ESA-01–10 before M10.2; all storage/session/dispatch gates and existing scope remain. No source change or verification yet.

## Checkpoint 045 — Batch 11 document extension (requirements only)
See DOCUMENTS_PRODUCT_SCOPE.md and DOCUMENTS_API_DISCOVERY.md. Scope approved, real API unknown. Extend M10.2 encrypted store design with versioned document assets and bounded binary signature evidence; no plaintext temp assets or silent cross-account access. M10.3 session/epoch/lease and export policy apply to documents. M10.4–7 staged scoped document metadata/assets, revision binding, durable local drafts and optional BAST work link. M10.8 typed finalization intent dependency graph; M10.9 verified operation-specific transport only; M10.10 unknown/partial outcome reconciliation and stale/reopened revision review; M10.11 distinguish document local capture and authoritative server FINAL + handover. No fake data crosses operational boundary. Mock in-memory feature can precede these gates, clearly demo-only. No database schema or API changes at checkpoint.

## Checkpoint 053A — encryption engine decision
ADR-002 (ADR-002_ENCRYPTED_STORAGE.md) selects Drift NativeDatabase + SQLite3MultipleCiphers as conditional primary candidate, superseding earlier SQLCipher preference; format/profile and actual native verification remain open. All ownership, isolation, no-plaintext, lease and dispatch gates unchanged. M10.2B next; documentation only, NOT TESTED.

## Checkpoint 053G — M10.2 acceptance boundary
A–G candidate authoring reviewed; M10.2 remains NOT ACCEPTED / OPEN (STORAGE_ACCEPTANCE_REVIEW.md). M10.3A session contract authoring can proceed without operational activation. Persistent catalog/vault/private opener, encrypted schema/migrations, durable review and native/local evidence must be completed before real persistence; session/lease and operation-specific API gates remain mandatory. No tests or production readiness claim.

## Checkpoint 054A — session architecture contracts
M10.3A source authored (SESSION_ARCHITECTURE.md): candidate-only fresh identity consistency, distinct profile/scoped failures, revoke/drain contracts and offline admission disabled. M10.3B synthetic coordinator next; actual authorization, native storage and lease policy gates remain open. No operational activation or runtime verification.

## Checkpoint 054G — M10.3 acceptance boundary
M10.3 A–G candidate source/design authored, NOT ACCEPTED / OPEN. See SESSION_ACCEPTANCE_REVIEW.md. M10.4A may proceed with source-only master data contract/design; actual operational master storage remains blocked by M10.2 G-03–08 and M10.3 SG-03–08. No real masterRead entitlement, data persistence, offline restore, dispatch or production use until implementation and local acceptance. Explicitly track prerequisite remediation; no implicit gate closure.

## Checkpoint 055A — master data design
M10.4A documents one atomic scoped master bundle (four datasets, one pointer, manifest/count validation), existing contract reconciliation and MD-A01–08 blockers. See MASTER_DATA_STORAGE_ARCHITECTURE.md. Next B synthetic domain/ports; C–H candidate schema/refresh/publication/freshness/security/review only. Actual operational persistence remains blocked by M10.2/M10.3 acceptance and backend scope/permission evidence. No code or tests at A.

## Checkpoint 055H — master data acceptance boundary
M10.4 A–H candidate source/design authored and reviewed, NOT ACCEPTED. See MASTER_DATA_ACCEPTANCE_REVIEW.md. Actual encrypted master persistence remains blocked by M10.2/M10.3 plus master-specific policy/implementation/evidence. Next M10.5A vehicle and GPS candidate contract/design only; GPS coverage explicitly unverified, no inferred assignment eligibility or new endpoints. No real data or operational activation. Dedicated remediation and local acceptance required before real storage.

## Checkpoint 056A — inventory candidate architecture
M10.5A reconciles eight approved vehicle/GPS read contracts and proposes independent generation pointers, explicit vehicle completeObserved vs GPS unverified evidence, bounded staging and typed local QR/identifier resolution. See INVENTORY_STORAGE_ARCHITECTURE.md. B–H synthetic source only; actual persistence depends on M10.2–M10.4 implementation and acceptance. No inferred availability/assignment, new API, mutation or operational activation.

## Checkpoint 056H — inventory acceptance boundary
M10.5 A–H candidate design/source authored and reviewed, NOT ACCEPTED. See INVENTORY_ACCEPTANCE_REVIEW.md. Real inventory requires M10.2–M10.4 operational remediation and inventory-specific acceptance. Next M10.6A calibration snapshot and local point draft/recovery architecture only; preserve immutable original/latest distinctions and approved Batch 07 contract, no operational activation/dispatch. All earlier blockers remain open.

## Checkpoint 057A — fuel calibration candidate architecture
M10.6A reconciles Batch 07 and proposes independent exact-target snapshot publication, unverified dedicated point observation, immutable original reference, revisioned local draft and used-ID ledger, guarded recovery/review. See FUEL_CALIBRATION_STORAGE_ARCHITECTURE.md. B–H synthetic candidate source only; actual persistent recovery and mutation dispatch remain blocked by M10.2–M10.5 and subsequent operation-specific gates. No new API or business permission.

## Checkpoint 057H — fuel calibration acceptance boundary
M10.6 A–H candidate source/design authored and reviewed, NOT ACCEPTED. See FUEL_CALIBRATION_ACCEPTANCE_REVIEW.md. Actual fuel persistence, permissions, historical draft recovery and dispatch remain blocked. Next M10.7A durable work records architecture only, separate from legacy demo and independent of server acknowledgement/device execution; no invented work-order backend. All M10.2–M10.6 operational gates remain open.

Checkpoint 059A — M10.8A reconciles eight documented mutation endpoints and blocked legacy outbox, proposes isolated synthetic anchor/plan rehearsal and future same-owner atomic completion/intent admission, explicit DAG, target holds, claim and attributed outcome lifecycle. See OUTBOX_OPERATION_ARCHITECTURE.md. B–H candidate only; no real dispatch, no source/schema in A. M10.2–M10.7 runtime NOT ACCEPTED; OB-A01–08 OPEN.
