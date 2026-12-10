# 064A — Playable preview source readiness

Pinned baseline: 6d1aa650c672093555a16bf5045bc1225049fc5a. Target: explicit unflavored debug synthetic demo; NOT TESTED. This is a targeted static review of roadmap and composition, not a comprehensive compiler or security audit.

| Journey | Current authored behavior | Remaining gate |
| --- | --- | --- |
| Authentication | Separate auth preview; explicit context review | Backend entitlement/lease/secure store; no demo bridge |
| Master/vehicle/GPS | Shared fabricated catalog; browse/search/scanner review; exact known inventory mapping | Actual scoped reads and cache; GPS completeness unverified |
| Installation/maintenance/manual measurement | Local work revision, completion and blocked demo outbox | Native DB/runtime, real work records and API semantics |
| Meter/assignment | Route-owned notes, re-review against original baseline | Temporary only; no durable proposal, dispatch, actual assignment or SMS |
| Fuel calibration | Exact synthetic baseline; persisted local point proposals | Actual native database tests; no operational store or mutations |
| FAP/BAST | Fake documents, technical projection, non-official PDF, route-owned draft, timed demo intent | Native PDF/canvas checks, actual Batch 11 contract, secure storage and verified eligibility |
| Sync Center | Transactional demo snapshot; filters, local details, integrity alerts, saved fuel summary | Real typed outbox/transport/reconciliation not registered; no dispatch |
| Preferences | Theme/language app-owned and temporary | Persistence not implemented; actual layout/device verification |

## Targeted correction

Vehicle Tools and BAST handover can lose route-owned changes on Back. Introduce DemoTemporaryExitGuard using PopScope, single confirmation, busy gate, exact current route check before confirmed pop. All notes across selected vehicles are covered, not just current vehicle. Handover detects technical fills, test captures, acknowledgements or a recorded demo intent. It does not store signatures, grant finalization, preserve draft across process death, or alter the existing lifecycle/timed review gate. Opening the confirmation may invalidate an active BAST review under the existing current-route policy. Cancel retains the draft, not necessarily the prior countdown.

## Confirmed source-tree blockers

The recursive Git tree at the baseline contains no android/ or ios/ directory, pubspec.lock, .g.dart, .config.dart or lib/l10n/generated outputs. pubspec and .fvmrc are source declarations, not resolved or installed toolchain evidence. Use the existing TOOLCHAIN, LOCAL_VERIFICATION and NATIVE_BUILD_VALIDATION procedures. No fake generated output or lockfile. SDK/dependency availability, build, analyzer, tests, camera/PDF, navigation, tablet orientation and encryption are unverified. No actual code generation or user testing requested in this checkpoint.

## Next

064B: consolidate manual demo journey checklist and fix concrete remaining source integration gaps, including startup ownership/refresh and static import/localization review as applicable. Do not claim full feature acceptance or expand synthetic scaffolding without visible value. Operational gates P4/P5, M10.2–M10.11, ESA, DOC and OB-A remain open. No production access or dispatch.


## Checkpoint 064B — demo resource ownership and local smoke readiness

Added DemoPreviewOwner/Root: explicit work/inventory ownership with value providers, scoped drainable fuel port, initial refresh diagnostics and close admission/drain before DB close. Failed startup closes acquired repository; recovery failure closes its handle. Ordinary inventory close semantics preserved, explicit root closeAndDrain added. Temporary fuel exit reuses shared exact-route guard; persisted fuel drafts can leave when not busy. No new persistence/schema/dependencies or dispatch. ARB key parity checked; no generator/compiler/test execution. See LOCAL_DEMO_SMOKE_CHECKLIST.md (14 scenarios, NOT EXECUTED). Native projects, resolved lockfile, generated sources and local build remain missing/unverified. Next 065 local provisioning/smoke on maintainer MacBook; 066 fix actual runtime findings; operational integration and acceptance still NO-GO. Successful root teardown is not OS process-death protection or a verified operational owner.
