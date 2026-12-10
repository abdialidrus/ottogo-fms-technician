# Synchronization foundation — contract gate

Current scope: work-session snapshots only. Existing demo outbox payloads are local JSON, not FMS API payloads. No transport is installed, no demo operation may be released or dispatched. The app recovers interrupted claims to unknown at startup.

States:
- blocked: no verified adapter/authorization; default for migrated and new rows.
- pending: explicitly released by a future verified adapter.
- inFlight: claimed in a SQLite transaction; attempt token rejects stale completions.
- retryScheduled: only after definitive evidence that the operation was not applied; bounded backoff (5 attempts).
- unknownOutcome: timeouts, exceptions, lost responses, missing confirmation proof, interrupted claims. Never automatically retry.
- conflict/rejected: terminal for this snapshot until a future reviewed resolution creates a new operation.
- confirmed: adapter supplied an authoritative receipt. Receipt must be opaque, non-secret and validated by the future adapter. It does not certify physical GPS execution.

Processor is transport-independent and not injected into the application. Store enforces one in-flight operation per database. Startup recovery requires exclusive ownership, not concurrent dispatch. No background scheduler. No generic HTTP retry assumptions.

Before real dispatch: verified authentication and account/site authorization; encrypted store; idempotency or exact reconciliation; backend-specific payload mapping; operation dependencies and remote ID mapping; version-aware conflict handling; pull/reconciliation; operation-specific verification constraints, including backend-owned odometer SMS dispatch. Unknown outcomes require evidence, never a user 'retry anyway'. The five-attempt budget and backoff are provisional. A retry limit is not proof of a server failure.

Tests are authored only; run locally, never on GitHub.

Checkpoint 022 scope: dedicated Secure Commands and Device Configuration are excluded; Device Diagnostics & Maintenance is deferred. Retain approved vehicle meter, assignment/odometer sync, and fuel-point operations only. No generic command or OTP transport. Batch 10 must distinguish durable local field work from backend acknowledgement and physical device execution; dedicated sync endpoints are not assumed. Existing demo work-session outbox is not an API mutation queue. Operational persistence and dispatch gates remain unresolved.

Checkpoint 023: M10.1 audit identifies unique session_id in demo outbox as incompatible with multi-operation work. Preserve state-machine semantics but introduce a separate scoped typed operational outbox, dependency edges and operation-specific acknowledgement/reconciliation rules. No release by connectivity or generic nonempty receipt alone. See OFFLINE_ARCHITECTURE_PLAN.md. No source changes or dispatch.

Checkpoint 038: demo Sync Center projects recorded statuses through typed read-only rows, flags local inconsistencies and unknown outcomes, labels confirmation/schedules as local records. No state-machine or store changes, no release/retry/reconciliation action. See SCANNER_SYNC_MIGRATION.md. NOT TESTED.

Checkpoint 059A — M10.8A design: retain legacy demo blocked semantics and do not reuse generic payload/boolean release/nonempty receipt for operational queue. Separate typed multi-operation candidate, exact terminal anchor, dependency graph and overlapping-target holds, claim/attempt identity and attributable outcome. See OUTBOX_OPERATION_ARCHITECTURE.md; proposed candidate lifecycle does not change legacy states. Actual mutation idempotency/authorization unverified, BAST provisional, no transport or dispatch. A design only; NOT TESTED.


## Checkpoint 063A — local Sync Center integration

Actual demo composition now reads work sessions, outbox and separate validated fuel proposal summary in one SQLite transaction via readDemoSnapshot; legacy fake repository fallback retained. Sync projection flags completed records without an outbox entry, separately from recorded statuses. Sync Center shows missing-outbox review and completed activity link; saved calibration and proposal counts are not queue entries, with unknown/corrupt summaries reported as unknown, not zero. Explicit local refresh on Sync tab entry and return from its fuel shortcut. No automatic recreation, enqueue, release, claim, transport, server confirmation or device execution. No schema/dependency changes; seven paired ID/EN labels, one focused regression source and existing native regression extended. NOT TESTED. OB-A01–08, M10.2/M10.3 and all operational gates remain OPEN. Next 063B: remaining synthetic sync review workflow and feature integration; actual synchronization remains NO-GO.


## Checkpoint 063B — read-only synchronization review

Sync Center now offers expandable local operation details and combined status/needs-attention filters. Typed integrity issues preserve original status and suppress invalid work joins; only allowlisted status-compatible local reason codes are mapped to labels. Raw reason, payload, receipt and attempt token are not displayed. Show recorded UTC and valid related work identity/update time, hide details while stale/busy, reset expansion on snapshot/filter changes. No retry/release/claim/reconciliation mutation or backend confirmation. Sixteen paired ID/EN keys, two focused regression declarations, no schema/dependency changes. Source only, NOT TESTED. 063A/B synthetic Sync Center source delivered, operational synchronization remains NO-GO under OB-A01–08 and earlier gates. Next 064A remaining integration/source-readiness review, prioritize concrete playable-preview gaps and record unresolved operational work rather than claiming full feature acceptance.
