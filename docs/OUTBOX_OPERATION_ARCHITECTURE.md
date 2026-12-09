# M10.8A — Offline outbox architecture and contract reconciliation

Checkpoint 059A; pinned review baseline bef5809cc0d2e08a63bb684a9201584fbf4ae387. Design only, 2026-12-09 WIB. M10.2–M10.7 synthetic candidates remain runtime NOT ACCEPTED. No executable source, schema, dependency, generated artifact, backend call, dispatch or deployment changes. All proposals below are app-owned candidate design, not verified wire contracts or approval to perform mutations.

## 1. Grounding and legacy audit

Sources inspected at pinned baseline: AGENTS.md; ENGINEERING_STANDARD_ADOPTION.md; OFFLINE_ARCHITECTURE_PLAN.md; SYNC_PROTOCOL.md; SCANNER_SYNC_MIGRATION.md; AUTH_CONTRACT.md; MASTER_DATA_CONTRACT.md; VEHICLE_CONTRACT.md; GPS_DEVICE_CONTRACT.md; DEVICE_ASSIGNMENT_CONTRACT.md; ASSIGNMENT_METER_MIGRATION.md; FUEL_CALIBRATION_CONTRACT.md and conflict review; DOCUMENTS_PRODUCT_SCOPE.md and DOCUMENTS_API_DISCOVERY.md; STORAGE/SESSION/WORK_RECORD_ACCEPTANCE_REVIEW.md; WORK_RECORD_STORAGE_ARCHITECTURE.md; lib/domain/sync_operation.dart; lib/data/sqlite_sync_store.dart; lib/data/sqlite_work_repository.dart; lib/features/synchronization/domain/sync_projection.dart; assignment intent and fuel draft source. These records derive from supplied examples, not current server traces. No live API verification.

| Finding | Source | Consequence |
| --- | --- | --- |
| OB-L01 one snapshot per session | sqlite_work_repository.dart sync_outbox.session_id UNIQUE, JSON completed work in transaction | incompatible with independent operation identity, multiple intents, edges and attributable receipts |
| OB-L02 generic payload and transport | ClaimedOperation.payload String, SyncTransport.submit | preserve as isolated legacy demo; no promotion into wire request or operational queue |
| OB-L03 insufficient release gate | SqliteSyncStore.dispatchEnabled, releaseBlocked, claimNext | boolean and connectivity cannot establish entitlement or contract; no new use of legacy release |
| OB-L04 ambiguous outcomes | SyncSnapshot.recoverInterrupted, settle/reconcile, SyncProcessor | retain fail-closed unknown outcome principle; nonempty receipt string is not authoritative proof; five-attempt retry budget is provisional legacy only |
| OB-L05 projection coupling | projectDemoSync treats duplicate session rows as inconsistent | valid for legacy one-row schema only; new projections must represent per-operation and dependency state |
| OB-L06 split fixture ownership | M10.6 fuel and M10.7 work each isolated private memory DB and receipt/namespace | two independent commits are not atomic; cannot bridge synthetic IDs/receipts to real API or claim cross-store integrity |

Legacy demo stays blocked, no migration, copying, upload, release or fallback. Existing tests remain unchanged. No cleanup of historical demo data. No generic work-order API; informal technician job assignment remains.

## 2. Approved operation contract reconciliation

Eight documented mutation endpoints from batches 03, 05 and 07. Approved discovery scope is not authorization, a verified contract or an implemented transport. All rows BLOCKED for real dispatch; exact response/status/error schemas must be reviewed in M10.9. Relative paths below reproduce the existing documentation only.

| Candidate kind | Existing documented mutation | Documented input | Acknowledgement candidate and mandatory unresolved gate |
| --- | --- | --- | --- |
| meterUpdate | PUT /api/vehicles/{id}/meter | hourMeter, odometerBaseKm, hourMeterBase, currentOdometerKm, odometerSource in example | root meter; required fields/full vs partial semantics, adjustment-log side effects, expected baseline and request attribution unknown |
| hourmeterCalibration | POST /api/vehicles/{id}/hourmeter/calibrate | hourMeter | root vehicleId, plateNumber, hourMeter, calibratedAt; time/precision, baseline, attribution and concurrent updates unknown |
| odometerCalibration | POST /api/vehicles/{id}/odometer/calibrate | odometerKm | root vehicleId, plateNumber, odometerKm, anchors/source/time fields; no local derivation of anchor/base, attribution or race protection verified |
| attachDevice | POST /api/vehicles/{id}/attach-device | deviceId encoded | root message, vehicleId, deviceId, odometerSync; verify target/preconditions and possible queued side effect; no automatic sync |
| detachDevice | POST /api/vehicles/{id}/detach-device | no body documented | root message, vehicleId, deviceId; vehicle-only route can affect changed target; atomic expected-device precondition or approved safe concurrency contract required |
| odometerSync | POST /api/vehicles/{id}/sync-odometer | no body documented | root message, vehicleId, odometerKm, odometerSync; backend owns SMS via 1GLOBAL, queue acknowledgement not physical execution; expected target, request correlation and status semantics unknown |
| fuelPointAppend | POST /api/fuel-calibrations/{id}/points | points array of mv, liters | 201 message,data[]; bulk limits/atomicity/partial outcome/duplicates/idempotency unknown; exact new ID mapping not proof of attribution |
| fuelPointCorrection | PUT /api/fuel-calibrations/{id}/points/{pointId} | mv, liters | 200 message,data object; exact active point identity, original values, revision/concurrency and attribution; example request/response differ, no inferred normalization |

Separate local replacement documentation: a replacement is NOT a ninth endpoint and must NOT be decomposed automatically into detach + attach. Keep review-only until backend-approved atomic replacement or explicitly approved staged workflow with partial outcome rules exists. Do not auto-calibrate, auto-sync, or produce an operation merely because evidence or work kind exists. Meter observation and pending raw calibration text are not an executable meter request. Full meter update cannot be auto-filled from observation. No inferred attachment eligibility from GPS unassigned intersection.

Read-only evidence paths (not dispatch): scoped vehicle detail/by-plate/meter/adjustment-logs; GPS detail/list/unassigned; device-history by vehicle; fuel list/detail/dedicated points. Adjustment logs lack request correlation; assignment history uses numeric IDs with no trusted encoded mapping and no actor/reason/correlation; empty history is not completeness. Latest matching values do not establish request attribution or atomic server preconditions. Fuel point coverage/revision unknown; count and exact matching measurements may be ambiguous. Authentication profile module/group metadata is not a verified grant. Master and GPS are read-only. No invented lookup/status endpoint, idempotency header, ETag or expected-device wire field.

Batch 11 functional scope only: existing eligible BAST finalization following completed installation, allowlisted missing-field fills, stable rows/signature slots, verified consent/wet-signature policy, handover and explicit timed confirmation. Technical FAP read-only. Brief lists PUT document, PATCH status and PATCH signing; not actual verified schemas. Proposed atomic finalization is not a route. Model a future document finalization family separately, but do not admit signature blobs, document payloads or executable BAST operations in B–H. If approved backend staged flow instead of atomic transaction, require separately reviewed per-step attribution, preconditions, partial FINAL/handedOver state and reconciliation. No FAP mutation, official asset generation, creation/reopen, arbitrary signature or document endpoint guessing. Optional installation BAST reference is not finalization intent or mandatory dependency.

Excluded: device configuration, secure commands, deferred diagnostics, vehicle/GPS creation/edit/delete, master/calibration create/edit/delete, point deletion, generic SMS/OTP or provider calls, generic URL/HTTP method/payload intent. No automatic execution from manual evidence.

## 3. Identity and immutable intent

Candidate namespace must be new reserved fabricated origin/account/store and typed partition (organization/group/creation entitlement epoch); B defines exact IDs and bounds, no real account namespace. Operation identity independent of work identity, unique and nonreusable within scoped store, not a server ID. Plan identity and immutable revision, operation ordinal, exact completed work revision/marker and explicit selected typed intent references. Include expected vehicle/device/calibration/point namespace, exact observed baseline and generation/window, local measurement and timestamp distinct from server time, policy/contract version, and dependency edges. Preserve original request, expected state and intent bytes; new review cannot silently rebase or overwrite. No secrets, bearer, SIM/ICCID, raw command, URL, arbitrary JSON, real signature, commercial fields or full work snapshot. Canonical typed representation with bounded scalar values; no inferred precision/unit conversion or server digest. A local operation ID is not a backend idempotency guarantee; no wire key/header until verified.

B may author closed synthetic variants for the eight documented kinds with fabricated target IDs, explicit unknown/observed precondition values (unknown is not known absence) and typed payload/observation refs. Keep local logical bytes and numeric tags lossless. Proposed caps: 32 operations per plan, 64 edges per plan, 256 plans, 1024 retained operations per store, 16 attempts and 64 lifecycle events per operation, 32 MiB logical store budget; B may reduce/adjust after explicit static analysis. Bounds are candidate safety limits, not production throughput or retry authorization; never silently evict unresolved records. Validate text UTF-8 and UTC, exact order, unique identities, numeric finite/range, canonical equality. Retain use-ID/attempt ledger including superseded/rejected records, no destructive compaction. Bound receipt/reference metadata; never store raw HTTP body.

## 4. Atomic local admission and storage boundary

Two distinct actions:
- Save/complete local work with zero selected operations remains valid offline; no backend or BAST prerequisite.
- Explicit reviewed selection of typed intents may be attached to exact terminal work revision. No implicit derivation from completion/evidence. If selection happens as part of a completion command, terminal revision + marker + entire selected plan + operation rows/edges must commit atomically under one future verified owner/database transaction, or none is published. If selection occurs later, use a separately atomic plan admission referencing exact retained terminal revision (no work rewrite, no claim it was atomic with earlier completion). Failure must preserve prior acknowledged work and unsaved explicit intent; no invisible partial plan, automatic retry, compensation or silent discard.

Do not use two private memory DBs or a cross-store FK as proof of atomicity. B–H rehearsal uses a NEW isolated synthetic memory aggregate with its own fabricated completed-work anchor and immutable typed evidence/intent fixture references, not a bridge to the existing M10.7 or M10.6 owners, real records, receipt tokens or API. Model exact anchor/plan/operation admission in same fixture transaction, explicitly not actual cross-feature completion integration. A future operational encrypted owner must contain authoritative work marker and typed outbox in SAME atomic DB transaction (or separately accepted equivalent protocol with proven crash consistency), plus verified binding of immutable source revisions. Actual integrated storage migration remains OB-A02. No change to current M10.7 completion or legacy outbox in A–H unless separately authorized and reviewed.

Proposed relational shape (not DDL): fixed fixture sentinel; workspace partitions; terminal anchor rows; immutable plan/root + plan membership/operation identity ledger; typed per-kind payload tables or exact variant constraints (no catch-all blob); scoped dependency edges; immutable lifecycle events; current operation pointer with exact prior/event CAS; attempt identity ledger; typed acknowledgement/reconciliation evidence and remote reference mapping; active claim reservation singleton per store. Composite keys/FKs bind origin/account/store/org/group/epoch and exact parent/anchor. Structural schema plus independent semantic reconstruction must verify counts, ancestry, graph, event transition, marker/pointer, bounded budgets and readback. No FK claim about another database. Store metadata exact scope, owner ticket separate from persistent creation provenance. Never rewrite old scope to current epoch, never dispatch old-epoch pending work without approved reauthorization process. No destructive migration or fallback.

## 5. Dependency graph and target concurrency

Explicit finite DAG within one immutable selected plan, edges point prerequisite -> dependent. Reject self, duplicate, missing, cross-scope/plan, cyclic, ambiguous kind/target mismatch; validate whole graph deterministically (stable operation ID tie-break). No implied business edges or guessed ordering. Initially no cross-plan edges; separate plans can conflict on targets. At most one in-flight operation per exclusive coordinated store. Reserve affected resource keys (vehicle assignment/meter, GPS identity, calibration master/point, future BAST) conservatively; unknown outcome or unresolved conflict holds overlapping targets/dependents, even if another plan exists. Cannot assume local store serialization prevents other devices/server actors; atomic backend precondition still needed. Candidate target conflict graph must reject unordered overlapping mutating intents unless explicit supported ordering/precondition exists. Explicit predecessor must have verified operation-specific acknowledgement and any exact required output binding before dependent eligible; then revalidate scope, freshness and expected remote state. A generic confirmed status, successful HTTP, missing dependency, unknown status or queued SMS cannot satisfy physical execution prerequisite. No automatically generated chain, no cascading execution or destructive compensation. B defines closed synthetic dependency predicates; unknown contract stays blocked.

## 6. Lifecycle and admission policy

Separate axes: local work completion; immutable operation plan admission; operational release eligibility; attempt state; attributed backend acknowledgement; physical execution observation; document server state; projection freshness. No single success flag.

Proposed candidate lifecycle: blocked (default, reasoned), pending (explicit admitted release rehearsal), inFlight (exact durable claim rehearsal), retryScheduled (only proven non-application + explicit retry policy), unknownOutcome (ambiguous attempt), conflict (review required), rejected (definitive terminal rejection with proof, not exhausted retry alone), confirmed (exact attributed acknowledgement), superseded/cancelled-before-dispatch (explicit review only with proven no unresolved effect). Budget exhaustion is blocked/review, not evidence of rejection. For B–H all transitions beyond blocked are explicitly fabricated rehearsal, no dispatcher or HTTP. No public release by boolean, connectivity, user click or synthetic receipt. Require exact owner, current ticket, state version/CAS, typed policy and evidence bound to immutable operation, exact claim/attempt identity, bounded time and graph/target checks. Release and claim distinct; recheck admission before handoff. Actual production release requires verified backend authorization, contract/preconditions, trusted freshness/lease, encrypted durable ownership and operation-specific acknowledgement/reconciliation. Initial real scheduling proposal explicit foreground review, no background scheduler or generic HTTP retry.

Claim persists unique attempt ID/ordinal, exact operation revision/contract/intent, start time, owner/session generation and singleton reservation BEFORE potential transport; compare affected rows and reconstruct before commit. Reused token, stale completion or late response must never settle another attempt. Interrupted claim after exclusive recovery becomes unknown, even if network never sent. If claim/settlement local commit ambiguous, stop owner, inspect exact prior/candidate in same owner; no second claim or network replay. Native DB/clock/integrity faults latch review. Scope revoke stops admission and projection, cancels cooperatively, drains admitted request; if remote effect possible, retain unknown internally without leaking data. Never claim remote rollback on logout, timeout or cancellation. Nonsettling worker blocks takeover. Durable crash/process-death recovery is future actual operational evidence, not memory rehearsal.

## 7. Outcome and reconciliation classification

| Observed result | Candidate classification / rule |
| --- | --- |
| Exact attributable operation-specific receipt + identity/intent/precondition contract | confirmed backend acknowledgement only; verify safe typed remote IDs; physical outcome remains independent |
| 2xx without proof, missing/malformed/mismatching body, wrong target, partial batch or lost response | unknownOutcome; preserve exact original intent/attempt, all known partial evidence, block overlapping targets/dependencies |
| 409 or observed mismatch | conflict/review when contract proves no side effect; otherwise unknown with conflict evidence |
| Definitive not applied, verified exact attempt attribution | retryScheduled only with explicit approved budget/backoff/precondition revalidation; otherwise blocked review |
| Definitive rejection, proven no effect and exact attribution | rejected; corrections require new reviewed immutable intent and link, no rewrite |
| Timeout, 5xx, network/cancel/revoke after possible send, interrupted claim, local settlement failure | unknown or local review lock; no auto-replay |
| 401/403 | suspend/deny scope and preserve possible remote effect; status alone not universal proof of non-application |
| 429 | auth login-specific policy does not authorize mutation replay; require operation-specific proof and delay policy |
| Equality of current server values or history rows | advisory only absent attributable correlation; not proof of application/non-application |
| Backend queued odometer SMS | separate backend queue acknowledgement; never physical execution proof |

No actual idempotency contract verified for any of eight mutations or Batch 11. Do not invent Idempotency-Key support. Future idempotency evidence must cover key scope, canonical payload binding, retention/expiry, repeated request result, conflicting payload, transaction/side effects, concurrent duplicates and authoritative lookup; only separately approved contract may justify replay. Conservative initial design does not retry unknown even with an assumed key. Reconciliation reads exact scope/target, validates provenance and maps typed proof to operation + attempt + intent + server reference. No user-entered "confirmed" or generic string. Partial fuel batch retains each attributable local edit/new server ID or unresolved evidence; never replay entire batch or guess remaining rows. Unknown/conflict holds affected targets; re-read/compare without mutating original. Only explicit proven resolution closes unknown; no deletion/timeout-based expiry, forced unblock, speculative compensation, or changing work completion. Supersession only after unresolved effect excluded, with retained lineage and fresh review.

## 8. Candidate stages (proposed)

| Stage | Deliverable |
| --- | --- |
| A | This design, legacy and API contract reconciliation, blockers |
| B | Pure Dart synthetic identity, anchor, typed immutable operation intents and explicit DAG/limits; ports and domain regression sources |
| C | Independent typed Drift memory schema, exact composite constraints, event/attempt ledger and protected generator pair; no generated placeholders |
| D | Private atomic fixture anchor/plan admission, exact DAG/target validation, readback and budgets; no real M10.7 bridge |
| E | Fabricated release/claim and lifecycle event CAS, attempt/nonreuse ledger, dependency/target reservation and guard; no transport |
| F | Typed synthetic outcome/receipt and reconciliation/retry-policy rehearsal, interrupted claim/local ambiguous commit, revoke/drain; no HTTP |
| G | Scoped minimal read projections, stale/blocked/review/dependency visibility, negative/security tests; no UI activation |
| H | Consolidated static review, corrections, local verification and gate matrix; M10.9A contract discovery/design only |

B–H source authoring only, local tests/formatter/analyzer/codegen/build deferred. Stage split may be refined for cohesive commits. Use feature-first synchronization domain/data, pure Dart Result/Failure, existing internal core; no new dependency unless actually needed and approved. Preserve legacy sync_projection and app composition. No actual dispatch or real data even after candidate review.

## 9. Open operational gates

| Gate | Required evidence before activation |
| --- | --- |
| OB-A01 | Actual backend technician permission and per-operation scope/epoch, reauthorization and revoked historical work policy |
| OB-A02 | Accepted encrypted durable owner, exact authoritative work/source references and same-transaction completion/intent admission, migrations/rollback/process-death proof; M10.2–M10.7 prerequisites |
| OB-A03 | Actual request/response/required fields/precision, expected-state preconditions, target namespaces and concurrency for all applicable operations |
| OB-A04 | Backend idempotency or authoritative attributable reconciliation including partial outcomes/retention and side effects |
| OB-A05 | Explicit operation dependency/target conflict rules, replacement and odometer execution/queue semantics, reviewed batch policies |
| OB-A06 | Trusted clock/lease, real claim lifecycle, exclusive worker/revoke/drain, permitted retry/backoff limits, capacity/retention/privacy |
| OB-A07 | BAST exact server contract, signature/allowlist/atomic or staged finalization, permission and official artifact rules; separate DOC gates |
| OB-A08 | Local SDK/lockfile/generated schema/analyzer/tests/native encryption and crash verification, authorized staging per operation and security acceptance |

All OPEN. No WR-A or M10.2–M10.7/ESA/DOC gate closed. Required test sources include wrong owner/epoch/anchor, forged receipts, missing/duplicate/cycle/cross-plan edge, overlapping target/unknown hold, exact budgets, atomic plan rollback and readback, stale claim token, interrupted claim, proof mismatch/partial batch, confirmed vs physical queued, no automatic retry, retry exhaustion, revoke/late result, local commit uncertainty, stale read, absence vs denied, and no legacy/HTTP integration. Native crash and real staging cases separately authorized. No tests, analyzer, format, codegen, SQL execution, build or deployment performed in A.

Verdict: M10.8A design authored; B synthetic contracts may proceed. Operational release and production NO-GO.
