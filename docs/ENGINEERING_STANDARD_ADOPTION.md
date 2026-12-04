# ADR-001 — Flutter engineering standard adoption (ESA-01)
Date: 2026-12-04. Status: user-authorized target, implementation pending. Source: user-supplied FLUTTER_MOBILE_ENGINEERING_STANDARD.md v1.0, reference HSE Mobile M0–M6.3. Static FMS baseline: a6bcb7380b00bc7c52604c73a5b11bbf736b8a2d. No runtime validation or dependency resolution.

## Decision precedence
Adopt the supplied standard as the project engineering baseline, adapted to FMS requirements. This supersedes earlier decisions to retain Provider/ChangeNotifier and raw SQL for operational storage; historical audit remains evidence of its pinned baseline. No full rewrite. Preserve existing contracts, guards, synthetic fixtures, source tests and historical commits. No product scope expansion. Six API discovery batches (01–05,07), 29 endpoint examples; 06/09 excluded, 08 deferred, 10 offline integration remains required. No new endpoints, API calls, mutation activation, real data in demo or CI. Phone/tablet/iPad portrait remains mandatory (native orientation restrictions need actual device verification).

## Baseline stack and gaps
| Area | Pinned FMS evidence | Target |
| --- | --- | --- |
| SDK/dependencies | pubspec.yaml: sdk ^3.11.0, Flutter >=3.41.0; no .fvmrc or pubspec.lock in tree | FVM exact pin, Dart bundled, tracked lockfile after actual resolution |
| Architecture | lib/domain, lib/data, lib/presentation | Feature-first modular Clean Architecture, internal lib/core, lib/app composition |
| State | main.dart MultiProvider; WorkController and InventoryController extend ChangeNotifier | bloc/flutter_bloc, bloc_concurrency, one operational state owner |
| Network | dio ^5.4.0; existing guarded adapters and mixed envelopes | DioFactory, validated ApiConfig, safe relative ApiClient, error transformer, typed Failure mapping; retain endpoint-specific parsers/status |
| DI/router | manual bootstrap, Navigator | isolated GetIt + Injectable, constructor injection, stable go_router ownership |
| Domain | feature-specific exceptions, direct contracts | native sealed Result/Ok/Err, immutable typed Failure, UseCase/StreamUseCase where useful |
| Persistence | sqflite ^2.4.2 demo only, plaintext | Drift operational relational DB + reviewed encrypted SQLite engine; no plaintext fallback; demo separate |
| Credentials/scanning | flutter_secure_storage ^9.2.4, mobile_scanner ^7.1.4 | retain capability, review compatibility/native permissions |
| UI/l10n | Material, existing adaptive layout, hardcoded labels | core/design_system tokens, semantic ThemeExtension, light/dark, gen-l10n + intl; ID default, EN proposed |
| Quality | analysis_options.yaml uses flutter_lints; test and integration_test sources exist | very_good_analysis, deterministic tests, local verify/build scripts, evidence-based acceptance |
| Native | no android/ios trees, local tool/bootstrap_platforms.sh | reviewed native projects and aligned dev/staging/prod flavors; no silent production default |

Reference SDK Flutter 3.44.8 / Dart 3.12.2 / FVM 3.2.1; Dart ^3.12.0 candidate. Reference packages bloc 9.2.2, flutter_bloc 9.1.2, bloc_concurrency 0.3.1, dio 5.11.1, get_it 9.3.0, injectable 3.0.0, go_router 18.1.4, intl 0.20.2, meta 1.18.0; build_runner 2.15.1, injectable_generator 3.1.3, very_good_analysis 10.3.0. These are supplied HSE reference versions, not verified FMS resolutions or current latest. Check actual SDK availability, transitive constraints, maintenance, licenses and supported field devices. Do not invent lockfiles/generated files or use overrides. Native min OS and IDs require project-specific review; do not blindly copy HSE.

## Project-specific adoption
- Drift + generator for operational snapshots/drafts/outbox; encryption is separate engine decision at M10.2. Secure credentials and encryption keys in platform secure storage; never silently use plaintext or migrate demo records to operational data.
- Freezed and json_serializable only where concrete DTO/state complexity warrants; native Dart core, no shared core_kit. Keep current validated handwritten parsers until equivalent migration; do not normalize away API envelope differences. FMS /api/ paths are not HSE /api/v1/. Preserve HTTP 201 for POST fuel points through explicit endpoint contracts.
- QR/barcode scanning required. Defer push, background sync, location and photo plugins absent actual need. Foreground/manual sync remains initial direction; no background delivery guarantee.
- Default deny for unknown scope, secure origin/prefix validation, no redirects, no raw secret logging, explicit cancellation and no blind retry. Maintain offline authorization, idempotency, concurrency, history mapping and reconciliation gates. Local field completion is not server acknowledgement or GPS execution.
- Use Cubit for simple screens, Bloc for ordered workflows; no dual state owner per feature. Keep legacy synthetic demo isolated during migration; retire ChangeNotifier/Provider after consumers converted. Avoid a God Bloc; concurrency transformers are per handler bucket, not global locks; cancellation and durable operation IDs are separate.
- Design tokens specific to FMS, not HSE colors. ID/EN localization proposed for internal technicians; preserve existing language semantics. Use actual parent constraints, 48dp reference targets, 320dp and 2x text scale, phone/tablet portrait, light/dark and semantic states. Reuse adaptive widgets with compatible ownership.
- Local verification only per user; author tests and scripts, no execution on GitHub or assistant-run tests/build. Track actual generated localization/DI outputs after generation on user workstation, not manually fabricated. No arbitrary coverage target; LCOV LH/LF, handwritten/generated separate. No auto repair, destructive cleanup, hooks, CI or deploy. Any unexecuted step is NOT TESTED, not accepted.

## Migration sequence (insert before M10.2)
| Milestone | Deliverable and later local acceptance |
| --- | --- |
| ESA-01 | Adoption ADR, gap matrix, updated roadmap and agent rules (this checkpoint). |
| ESA-02 | FVM candidate/pin, manifest strategy, native setup plan, strict lints; actual SDK/dependency resolution and lockfile pending local evidence. |
| ESA-03 | Pure Dart Result/Failure/UseCase contracts and synthetic tests; safe metadata, equality, immutable validation. |
| ESA-04 | Secure Dio foundation, URL/status/error guards and fake-adapter regression sources; preserve existing paths and semantics. |
| ESA-05 | AppConfig + isolated GetIt/Injectable composition and disposal; actual generated registration pending local generation. |
| ESA-06 | BLoC/Cubit state/concurrency foundation and scoped lifecycle. |
| ESA-07 | go_router, common bootstrap and development/staging/production separation; no live routes until allowed. |
| ESA-08 | Migrate authentication, inventory, work, fuel and sync presentation by vertical slice, preserve tests and original contracts; remove old state ownership only after consumers migrated. |
| ESA-09 | core/design_system and gen-l10n; responsive widgets and accessible localizations. |
| ESA-10 | Local verify.sh and verify-builds.sh, fixture tests, static review and handoff. No test execution here. |
| M10.2 onward | Drift encrypted operational DB, session, scoped snapshots, durable drafts/outbox, gated mutations and operational integration as in OFFLINE_ARCHITECTURE_PLAN.md. |

Implementation may proceed with clearly labeled local-verification debt as requested; do not represent code as verified. Generated files/lockfile/native builds and encryption support require actual local toolchain. All release blockers remain. No routine user confirmation for scoped technical implementation; request only materially missing backend/business policy. No production access.

Checkpoint 025: ESA-02 configuration authored; see TOOLCHAIN.md for provisional exact pin, strict analyzer, FVM-only native template generation and staged manifest plan. Runtime constraints intentionally unchanged until consumed; real dependency/lockfile and native acceptance remain local. Next ESA-03.

Checkpoint 026: ESA-03 pure Dart domain contracts and test sources authored. See CORE_DOMAIN.md for typed metadata policy and migration boundary. Next ESA-04; no runtime acceptance claimed.

Checkpoint 027: ESA-04 secure networking foundation authored, see NETWORKING.md. Dio reference constraint updated; local compatibility, tests and feature adoption pending. Next ESA-05.

Checkpoint 028: ESA-05 DI/config foundation authored; see DEPENDENCY_INJECTION.md. Actual generated registration and lockfile pending; no verified compilation. Next ESA-06.

Checkpoint 029: ESA-06 first BLoC/Cubit vertical slice authored for synthetic inventory. bloc/flutter_bloc added; bloc_concurrency deferred until first event-based workflow. No operational DI factory for legacy demo; constructor-injected route/shell ownership. See STATE_MANAGEMENT.md. Next ESA-07; local acceptance pending.

Checkpoint 030: ESA-07 Dart route/bootstrap foundation authored; see ROUTING_BOOTSTRAP.md. Native flavor/scheme generation and verification remain explicitly pending, as do generated DI and lockfile. Next ESA-08.

Checkpoint 031: ESA-08.1 work-session demo migration authored, direct Provider removed and bloc_concurrency consumed. See WORK_SESSION_MIGRATION.md; next ESA-08.2 authentication. Local acceptance pending.

Checkpoint 032: ESA-08.2 split into A (typed domain/presentation, authored) and B (guarded authentication transport, next). No scope or release gate change. See AUTHENTICATION_MIGRATION.md.

Checkpoint 033: ESA-08.2B guarded auth transport authored; both auth migration subphases now have source implementation, local acceptance pending. Next ESA-08.3 master data.

Checkpoint 034: ESA-08.3 typed master-data guarded remote and staging repository authored; legacy synthetic storage preserved, real publication deferred. Next ESA-08.4; local acceptance pending.

Checkpoint 035: ESA-08.4 vehicle/GPS guarded read migration authored; staging only, no operational publication. See VEHICLE_GPS_MIGRATION.md. Next ESA-08.5.

Checkpoint 036: ESA-08.5 guarded history and review-only assignment/meter intents authored. See ASSIGNMENT_METER_MIGRATION.md. Next ESA-08.6; local acceptance pending.

Checkpoint 037: ESA-08.6 guarded fuel reads and in-memory draft Cubit/panel authored. See FUEL_CALIBRATION_MIGRATION.md. Next ESA-08.7; local acceptance pending.

Checkpoint 038: ESA-08.7 scanner and Sync Center migration authored; synthetic-only state owners retained, no dispatcher. See SCANNER_SYNC_MIGRATION.md. Next ESA-08.8; local acceptance pending.

Checkpoint 039: ESA-08.8 targeted static architecture review and corrective refactors authored; ESA-08 source milestones 9/9, runtime acceptance OPEN. See ESA08_ARCHITECTURE_REVIEW.md. Proposed ESA-09.1 visual foundation, ESA-09.2 components, ESA-09.3 localization scaffolding, ESA-09.4 consumer migration/review. Then ESA-10, resume M10.2. No scope/release gate changes.

Checkpoint 040: ESA-09.1 FMS visual foundation authored, existing teal retained, light/dark theme integrated with all existing shells. See DESIGN_SYSTEM.md. Next ESA-09.2; acceptance pending.

Checkpoint 041: ESA-09.2 eight standard presentation components authored; caller-owned labels and actions, responsive heading, accessible progress and explicit confirmation. Consumer migration pending ESA-09.4. Next ESA-09.3 native localization. Local acceptance pending.

Checkpoint 042: ESA-09.3 native localization foundation authored; generated source and local acceptance pending. Next ESA-09.4 feature localization and component consumer migration. See LOCALIZATION.md.

Checkpoint 043: ESA-09.4A auth/dashboard localized consumers authored; split remaining migration into ESA-09.4B inventory/activity/scanner/sync and ESA-09.4C editor/fuel/history review. ESA-09.4 remains open.

Checkpoint 044: ESA-09.4B field consumers authored; ESA-09.4C remains pending. No runtime acceptance.

Checkpoint 045: DOC-01 scope approved; Batch 11 actual API discovery deferred, mock-first route documented separately. ESA-09.4C and ESA-10 remain next for original engineering adoption, then DOC-03A/04A demo slices. See DOCUMENTS_PRODUCT_SCOPE.md and DOCUMENTS_API_DISCOVERY.md. No dependencies or executable feature added; local acceptance pending.

Checkpoint 046: ESA-09.4C field editor consumers authored; ESA-09 source authoring complete, local acceptance OPEN. Next ESA-10 quality tooling and handover, then DOC-03A synthetic Documents. No runtime validation.

Checkpoint 047: ESA-10A mandatory quality gate authored, fixture methods written but NOT TESTED. ESA-10 remains open until ESA-10B source delivery; actual acceptance remains deferred. Next DOC-03A after ESA-10B.

Checkpoint 048: ESA-10B source authored; all ESA stages have source deliverables, but local acceptance remains OPEN, NOT TESTED. No production readiness claim. Next DOC-03A per approved documents scope.
