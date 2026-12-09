# M10.7H — Consolidated static acceptance review

Checkpoint 058H. Reviewed source baseline 4cece187d268ad10d6ecb0dc6bdc2c195dc7b7de and targeted corrective patch in this checkpoint. Verdict: STATIC REVIEW COMPLETE / SYNTHETIC CANDIDATE AUTHORED / RUNTIME NOT ACCEPTED. This is not production acceptance. M10.8A architecture-only planning may proceed; no operational implementation or dispatch authorization inferred.

## Method and evidence

Inspected exact remote tree and pinned source, adopted engineering standard v1.0 (user-supplied), AGENTS, ESA ADR, offline/work record architecture and checkpoint records. Reviewed work domain identity/payload/history/evidence/capture, owner/receipt/recovery/projection boundary, typed codec and nine-table DDL, storage reconstruction/transactions, local verifier protected/required pairs, candidate test declarations and targeted negative assertions. Inspected all 17 Dart files in lib/app and main entrypoints for composition references: only legacy demo work adapter/usecases/BLoC references in legacy_preview.dart, no candidate owner/database registration in inspected application sources. No code generation, compile, analyzer, formatter, SQL execution, runtime tests, dependency resolution, native builds, CI, live API or deployment. Static inspection does not prove compilation, package compatibility, engine behavior, SQL constraints at runtime or security under arbitrary external mutation.

## Findings and correction

| ID | Severity | Evidence | Disposition |
| --- | --- | --- | --- |
| WR-H01 | Medium contract consistency | CandidateWorkHistory.apply previously allowed newly appended evidence captured before prior current recordedAt; WorkDraftFixtureStorage.reconstruct rejected that exact temporal relation. Owner staging already prevents it. | Align pure-domain append with prior revision lower bound; preserve older retained evidence and pinned observation windows. New domain regression source. NOT TESTED. |
| WR-H02 | Medium integrity error mapping | reconstruct previously could expose ArgumentError from domain constructors for malformed but structurally accepted persisted rows (e.g. C1 text); owner and recovery had separate wrappers. | Normalize persisted domain ArgumentError to redacted FormatException at reconstruction boundary, retaining separate guard/DB failure behavior for non-ArgumentError. New relational regression source. NOT TESTED. |
| WR-H03 | Open operational blocker | Actual generated Drift part, lockfile, Android/iOS directories absent; pinned package/SQLite runtime, strict analyzer and native assets not verified. | WR-A08/ESA gates remain open; actual local provisioning required. |
| WR-H04 | Open operational blocker | Fixed fixture partition/ticket, memory ledger and synthetic acknowledgement/projection seams; no actual authorization, trusted clock, durable encrypted owner or native crash recovery. | WR-A01/04/06 remain open. Real SQLite faults hard-latch; no unsafe recovery or fallback. |
| WR-H05 | Open product/security blocker | Fixture completion policy and evidence namespace/coverage, limits and retention, backend idempotency/authorization not approved operationally. | WR-A02/03/05/07 remain open. M10.8A design only. |
| WR-H06 | Deferred performance/UI | List replays every bounded history, owner is serialized, projection generation only, already-returned data cannot be revoked retroactively. | Measure on real devices; separate approved UI lifecycle and secure freshness/lease. No performance or UI acceptance claim. |

No broad refactor or analyzer suppression in this checkpoint. Formatting and lint debt remain unverified. The public fixture helper/DB is a test boundary, not a production authorization boundary; its guard must be supplied by the trusted owner. Receipt/projection token object identity is not an operational security credential. CandidateWorkHistory.start permits pure-domain seeded fixture evidence; owner create/relational replay requires empty initial evidence. Pure-domain save is a model transition; owner exposes separate text-only and evidence-only commands. No business policy changes.

## Acceptance matrix

| Stage | Static evidence | Runtime |
| --- | --- | --- |
| A | Architecture, boundaries, gates | NOT ACCEPTED |
| B | Typed immutable IDs, work revisions, evidence, payload, fixed policy, bounded data; WR-H01 patched | NOT TESTED |
| C | Nine typed tables, composite FK, draft ancestry, exact marker/pointer; real generated source absent | NOT TESTED |
| D | Fixed catalog, request echo and exact typed observation, cancellation and clock admission; no real cross-feature integration | NOT TESTED |
| E | Private owner/serial gate, exact receipt/absence, typed replay, ledger, logical budget, pointer CAS last; WR-H02 patched | NOT TESTED |
| F | Local terminal marker atomicity and immutable completion, one pending candidate and read-only same-owner inspection; controlled loss only | NOT TESTED |
| G | Scoped list/detail and absence token, deterministic cursor, history/evidence provenance, stale/revoked publication gating | NOT TESTED |
| H | Source review, targeted corrections, verification checklist and open gates | NOT ACCEPTED runtime |

Test declaration inventory at baseline: contracts 19, schema 12, capture 18, relational storage 21, owner 43 = 113. H adds one contract and one storage regression: contracts 20, schema 12, capture 18, relational 22, owner 43 = 115 intended Dart declarations. Two M10.7 CLI fixture methods remain; 11 legacy work test declarations (7 BLoC +4 repository) separate. Counts are source declarations only, not passing tests, coverage, compilation or runtime evidence. Test source audit sampled implementation and negative assertions; no claim every path executed or every lint defect eliminated.

## Local verification sequence (developer MacBook only, not executed)

1. Use exclusive checkout of final 058H commit; preserve existing work and review Git status. Read TOOLCHAIN.md, LOCAL_VERIFICATION.md and NATIVE_BUILD_VALIDATION.md. Provision FVM and exact Flutter 3.44.8/bundled Dart 3.12.2; inspect versions.
2. Resolve dependencies intentionally with pinned SDK (fvm flutter pub get), inspect and commit actual pubspec.lock after review. Run fvm flutter gen-l10n and fvm dart run build_runner build, inspect actual generated output and commit approved artifacts. Never synthesize generated files or use broad overrides/delete-conflicting-outputs. Verify all prior schema/generated pairs including work_candidate_schema.drift and work_candidate_database.g.dart.
3. With generated prerequisites available, inspect format/analyzer output and resolve debt in reviewed source commits. No blanket lint suppressions. Run focused fvm flutter test test/features/work_sessions (includes 11 legacy declarations), and Python CLI tests with python3 -m unittest discover -s scripts/tests -v. Preserve actual stdout/stderr and exit status. Focused candidate suites are also separately runnable by path.
4. Run ./scripts/verify.sh and optionally ./scripts/verify.sh --randomize-seed 20261209 per documented policy; no unapproved automatic retries or repair. Review LCOV evidence, handwritten/generated split, Git diff and generator/lockfile invariance. No arbitrary coverage threshold. Record actual results and any failures before acceptance.
5. Provision reviewed native metadata/config per ESA-10B separately and verify actual Android/iOS debug/development builds using documented verify-builds.sh arguments. Confirm runtime schema, SQLite foreign keys, actual transaction rollback and typed meter round trip on supported native engine, encryption capability and eventual durable owner under separate authorized milestone. No operational data, API mutation or deployment.
6. Keep WR-A01–08, M10.2–M10.6, ESA and DOC gates open until their specific evidence is accepted. Even successful synthetic tests cannot establish native process-death recovery, actual permission/lease, approved SOP, data freshness or outbox delivery.

## Next boundary

M10.7 static authoring and review closed, runtime NOT ACCEPTED. M10.8A offline outbox architecture & contract reconciliation only: read existing blocked legacy outbox, approved API discovery and M10.2–M10.7 contracts; define pinned completed revision, typed intents/dependency graph, local atomic admission, idempotency/reconciliation/unknown outcomes and fail-closed dispatch. No operational outbox source implementation in 058H. No real endpoint, session, mutation, delivery or deployment inferred. Production NO-GO.
