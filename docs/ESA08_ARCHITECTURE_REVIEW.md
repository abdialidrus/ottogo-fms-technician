# ESA-08.8 — Architecture and legacy removal review
Checkpoint 039. Static targeted review of baseline eacf00423de5b7fa33ecf1566c25d1c3e2dc2970 and corrective commits 70047fee832ff7611fcb4d26884b90a1b32c6f8d and 3d07e800d40fe643a15003b3c54d0af49610f287. Source-authoring review only, NOT TESTED, not compiler/analyzer acceptance. Standard: Flutter Mobile Engineering Standard v1.0 sections 4–8, 10–15, ADR-001 and AGENTS.md.

## Evidence and limits
- Inspected four entrypoints and eleven application/config/DI/routing source files (15 total), 19 feature-domain source import lists, 12 legacy presentation source import lists, selected core networking, parser/remote pairs, domain entities, state owners and synthetic regression fixtures. Compared legacy vs guarded master query sets and selected vehicle/GPS/history/fuel/auth contracts. No framework import in the inspected 19 feature-domain files. No raw historical Dio gateway or SyncProcessor wiring found in inspected entrypoints/composition. Legacy demo SQLite is only used by the explicit unflavored debug preview branch in inspected composition. No assertion of exhaustive transitive/runtime reachability.
- Whole-tree automated source import/cycle inventory was attempted but exceeded connector call limits; targeted smaller reads succeeded. No complete repository-wide symbol/type resolution, Dart parser, analyzer, formatter, build, pub resolution, generator or tests executed. A suspected missing VehicleDeviceSummary import in two tests was disproved by actual vehicle.dart re-export; no fix required.
- Verified source fixes: extract work-kind labels/icons from shell into feature presentation helper, remove four back-imports (ActivityScreen, WorkEditor, ScanResolutionScreen, SyncCenter); do not move Flutter UI labels into pure domain. Shared master failure mapping moved to lib/domain/master_failure_mapping.dart, decoupling vehicle/fuel feature domain from master repository implementation. Shared ScopedReadClient adopted by master adapter, rechecks scope after token supplier; query keys and parser unchanged. Shared safe record segment helper; full-span raw API base validation before Uri normalization. Added one synthetic revocation regression test and three inputs to existing invalid-base test. No test execution. Configuration documentation labels clarified as external work; keys, validation requirement, enum and persisted JSON shape unchanged.
- User has authorized source authoring and GitHub commits only, with local verification deferred. No live API or deployment; no source-declared operational dispatch enabled.

## Legacy retention decisions
| Component | Disposition and rationale |
|---|---|
| WorkController / direct Provider | Removed in ESA-08.1; do not reintroduce. flutter_bloc may depend on provider transitively. |
| AuthSession / LegacyAuthRepository / preview vault | Retain; currently used by guarded auth preview. No offline restore; operational multi-environment isolation not established. |
| DioAuthGateway and legacy raw Dio read adapters (master, vehicle, GPS, assignment history, fuel) | Retain as historical contract/comparison baseline, no registration in inspected composition. auth_network_test imports legacy gateway. Do not use for new operational wiring. Remove only after local parity verification and complete consumer search. |
| lib/domain and lib/data contract/entity/parser files | Retain; new features intentionally reuse reviewed contracts and traversals. Incremental shared-domain migration rather than wholesale rewrite. |
| Demo SQLite work/inventory/sync store, demo state owners | Retain for isolated synthetic demo and integration tests. Never publish real data here. Demo DB owner/lifecycle and shared snapshot read transaction remain verification debt. |
| Legacy snapshot repositories/stores | Retain for contract/integration fixtures, do not wire real data through old store replace guards. |
| SyncProcessor / SyncSnapshot / SqliteSyncStore | Retain state-machine baseline; no dispatch registration or UI release/retry action. New scoped multi-op outbox separately M10.8. |
| Existing controlled adaptive fuel/history UI | Retain pending actual operational composition and widget acceptance. |

## Acceptance gates and remaining findings
| ID | Priority | Status / required work |
|---|---|---|
| A08-01 | Build blocker | injection.config.dart missing by design; run actual build_runner on pinned resolved toolchain; commit authentic generated output. No fabricated generated file. |
| A08-02 | Build blocker | pubspec.lock absent; resolve SDK/package graph locally; actual Flutter/Dart, dependency API compatibility, native targets and flavor IDs/schemes unverified. |
| A08-03 | Quality | Strict analyzer/format debt across historical and authored sources; full source symbol/type resolution not performed. No broad suppressions. Full unit/widget/integration regression and coverage evidence needed. |
| A08-04 | Security/operational | Session coordinator, credential namespace, host allowlist, entitlement keys and offline lease missing. Scoped callbacks are not authorization, atomic publication or cancellation. Legacy auth preview uses one namespace and may leave server token after teardown; no operational access. |
| A08-05 | Operational | Drift + verified encryption engine/key management, transactional scope epoch, cache coverage and durable drafts/outbox pending. Synthetic DB unchanged. |
| A08-06 | Operational | GPS completeness, numeric history identity mapping, calibration points completeness and server revision not verified. |
| A08-07 | Operational | All mutations gated by operation-specific preconditions, idempotency, reconciliation/attribution and auth; no blind retry or SMS. |
| A08-08 | Runtime | State lifecycle, widget rapid navigation/stale results, camera permission/native disposal, editor autosave and process death, tablet/2x accessibility, transport MIME and actual path serialization not tested. |
| A08-09 | Architecture | Old adapters and shared legacy contract location still intentionally retained; feature data adapters depend on scoped vehicle contract where needed. Complete consumer inventory and local parity required before deletion. |
| A08-10 | UI | Existing theme and Indonesian text still historical, no native localization or new design system yet. ESA-09 next. |

## Verdict and next
ESA-08 all nine planned submilestones have source implementation/review; runtime acceptance remains OPEN. No readiness claim for production or field operation. ESA-09 design system and localization can proceed with safe isolated demo/auth preview and standalone components, using FMS-specific visual identity, Material 3 light/dark semantic tokens, ID/EN native gen-l10n, accessible responsive portrait layouts. Split into ESA-09.1 visual foundation, ESA-09.2 reusable components, ESA-09.3 localization scaffolding and ESA-09.4 consumer migration/review; this sequencing is an engineering proposal, not a change to approved product scope. Generated outputs only from real local generators; no tests/analyzer/build/CI/live API. ESA-10 local quality scripts before M10.2 encrypted persistence. Preserve all operational gates.
