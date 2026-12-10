# Checkpoint 060A — Feature-first playable preview

User direction (2026-12-09): accelerate visible product development, minimize new testing overhead, and prioritize an app the maintainer can try personally. Supersedes the sequential candidate-only milestone order, not the engineering/security requirements. Baseline 5c2adc18d9fb09620d23c4bfb47429aa589d79c5. M10.8C–H paused at B; existing candidate code/test sources and open gates retained. No runtime acceptance or deployment.

## Immediate playable target

Explicit unflavored debug synthetic demo, not a real FMS session. Existing dashboard, work sessions (installation, maintenance and manual measurement), local drafts, inventory, scanner, activity, read-only sync and FAP/BAST. 060A connects the existing fuel point editor/Cubit to the demo dashboard using five fabricated points and static fixture review. Local corrections/additions/discard and chart available for manual exploration; route-scoped changes reset on exit, not durably saved. No cross-feature receipt, actual API adapter or data bridge. Default launch stays locked. Auth preview remains isolated and must not be combined with demo.

## Reprioritized execution

| Step | Visible deliverable |
| --- | --- |
| P0 | Provision local FVM, Android/iOS template, actual dependencies and l10n; launch demo and address real build/runtime blockers first |
| P1 | Complete main demo journeys: inventory and selection, installation/maintenance, fuel measurement and point editor, activity and documents |
| P2 | Connect sample assignment history, meter and explicit assignment intent review; no actual mutations |
| P3 | Improve consistent navigation, validation and draft UX, tablet portrait, ID/EN; manual review on device |
| P4 | Integrate verified real read-only API vertical slices only after actual storage/session/permission acceptance and separate authorized staging evidence |
| P5 | Resume operational persistence/outbox/transport/reconciliation and security remediation, prioritizing actual product needs; release gates remain mandatory |

Use existing models/widgets/use cases rather than expanding synthetic persistence scaffolds ahead of visible workflows. New regression sources only for critical integrity/security or actual bug fixes when they materially help; no large speculative test matrices or repeated architecture reports for routine UI work. Preserve existing tests and verifier. No broad lint suppressions, generated placeholders, fake lockfile or weaker guards. Developer runs minimal smoke checks first, full local quality and security acceptance before operational release. User tests demo manually; record actual failures and fix first. Manual demo is not UAT for production.

## First launch on MacBook (not executed)

Use existing clean checkout or clone, review local changes before pulling; no force/reset. Follow TOOLCHAIN.md, pinned SDK and actual native setup. In an exclusive checkout:

    git pull --ff-only origin main
    fvm install 3.44.8
    fvm use 3.44.8
    fvm flutter --version
    fvm dart --version
    # Only if neither android nor ios directory exists:
    bash tool/bootstrap_platforms.sh
    fvm flutter pub get
    fvm flutter gen-l10n
    fvm flutter devices
    fvm flutter run --debug -t lib/main.dart --dart-define=FMS_DEMO_MODE=true

Use -d with an actual device ID when needed; unflavored only. Actual SDK/package availability, Xcode/Android prerequisites and compilation remain unverified. No full test or analyzer suite required before attempting isolated manual demo. If missing generated part blocks the build, run actual pinned build_runner build after reviewing generator configuration; never fabricate output. Review actual lockfile/native/generated files before committing. Stop on dependency/compiler errors and report exact diagnostics; no overrides. Configured flavors and operational release still require documented quality/security gates.

Manual smoke: open demo home, create/save/resume and complete one fabricated work session, search inventory, open Fuel Calibration and add/correct/discard a sample point, review chart, return (temporary changes reset), explore documents and read-only sync. No live API, real customer data, actual assignments or dispatch. Camera/native PDF may need device-specific setup.

Checkpoint 060A adds UI composition only, no tests authored/executed; compilation and runtime NOT TESTED. Open OB-A01–08, WR-A, storage/session/native/ESA/DOC and all earlier gates unchanged. Next: P0/P1 actual developer launch feedback and feature-first demo integration, not M10.8C by default.

## 060B — vehicle tools vertical slice
User explicitly deferred manual testing until all features are finished; P0 remains unverified but no longer blocks safe demo authoring. Connected dashboard to a route-owned Cubit and two fixed synthetic vehicles (one assigned, one unassigned), static history, attach/detach/replacement documentation and vehicle-scoped odometer-sync intent, HM/KM input, original baseline/difference and local intent review using existing use cases. No actual assignment change, replacement decomposition, SMS, meter mutation, outbox or persistence. Temporary notes per vehicle retained only while the route is open (max 100 total); fixture catalog is separate from legacy inventory and fuel page. Existing history view retains its Indonesian labels. New labels ID/EN; genuine gen-l10n required. No tests/build/analyzer/codegen executed or new tests authored. Next P3: connect navigation and coherent sample journeys, improve draft UX and document flow; then remaining feature backlog before user testing. Operational P4/P5 gates remain open.

## 060C — coherent vehicle navigation
One shared fabricated catalog in explicit demo; additive inventory seeding preserves all existing rows and skips identifier/ID collisions, exact known fixture ID+identifier+site mapping only. Dashboard fuel selector and Vehicle Detail link to vehicle-specific calibration (200 L/120 L fabricated examples), pinned meter/assignment tools and static history. Work start from vehicle detail rechecks current local inventory snapshot and seeds exact vehicle reference; GPS selection remains explicit. Unmatched retained inventory rows never mapped to fabricated vehicle tools. No automatic assignment, point submission, real API or document linkage. Route-local notes/edits reset on exit. No new tests, compilation or device run. Next completed installation/document navigation, draft UX and remaining feature integration.

## 060D — completed installation to existing BAST
Known local completion receipt with successful refresh and exact completed revision enables optional next-step dialog; read-only installation detail can reopen BAST list later. No BAST required for completion. Existing list/detail/technical FAP/PDF used, explicit selected document confirmation binds work ID/revision and exact BAST detail/revision to one route-local handover draft; immutable draft transitions preserve the association. No unit-row mapping, inferred eligibility, copied work data/signatures, auto installation acknowledgement, wet signature, server FINAL, or durable link; context disappears on route exit. Standalone synthetic document workflow remains available. Existing timed confirmation and blockers unchanged. Nine paired labels; genuine gen-l10n pending. No new tests/analyzer/build/codegen/API. Next draft/workflow UX, remaining demo polish and later operational integration; no interim testing request.

## 060E — draft and completion UX
Autosave no longer schedules while writing, reviewing or blocked by save/refresh failure; known failure recovery refreshes local snapshot and requires exact retained draft revision (or confirmed absence for new draft) before explicit save, uncertain write cannot be retried by editor. Exit warning preserves user choice; unsaved changes can be lost on exit. Existing revision CAS and completion checks remain. Completion dialog displays immutable work summary and keeps review tied to edit generation/revision; read-only completed details also show summary. Inline local validation issues, UTC last known saved time, local dashboard statistics by state/kind and shortcuts to filtered activity, stable sorting. No production persistence changes. 16 paired labels. No new test source or runtime validation. Next UI/UX polish and remaining functional backlog, then local stabilization; real API/operational sync gates still open.

## 060F — appearance, localization and navigation polish
Preview-only display settings via app-owned Cubit and RoutedApp locale/themeMode props; system/light/dark and system/ID/EN, restore defaults, no durable preferences or auth impact. Same router owner and stable home widget intended across preference changes. App bar settings and selected-tab refresh; full demo notice scrolls on dashboard; start/resume first, grouped tools, compact statistics, guarded duplicate work-editor entry. Assignment history translated using generated localization (Indonesian fallback for standalone existing widget fixture); number formatting of meter observations follows language; constrained fuel selector. 31 paired keys (one String placeholder). No new dependencies, DB migrations, test sources, test/build/analyzer/codegen, operational access or dispatch. Next 060G remaining demo functionality and static source readiness, then real integration according to open gates. Manual testing deferred.

## 060G — remaining vehicle workflows
Full meter proposal requires explicit five-field input, shows nullable baseline and proposed values, reuses RecordMeterUpdateIntent and reviewMeterIntent, never derives anchors or sends data. Two fabricated candidate GPS IDs selected explicitly for attach/replace; no assignment state change or eligibility claim. Static adjustment log for each demo vehicle, separate from route-local intents. GPS Detail shows exact synthetic relation where known, links to pinned Vehicle Tools, and starts work with exact current GPS inventory reference (vehicle selection remains explicit). No schema/dependency changes, no new test sources or execution. Demo source still requires native provisioning, pinned SDK/dependency resolution, genuine l10n/generated parts and compilation; no operational readiness claim. Next static source readiness, then verified real read-only vertical slices only under P4 gates.

## 061A — auth/profile context integration (P4 preparation)
Existing online auth preview remains explicit debug-only and separate from demo. Preserve exact flat/nested auth/me organization IDs; display review context for active account, non-first-login, confirmed active matching organization and unique active matching group. Selected exact object is in-memory only and removed while refresh is busy, stale, or logged out. No fabricated epoch, grant or WorkspaceIdentity, no additional API request or real storage. Two critical regression sources (organization mismatch, duplicate/copy group selection) added, not executed. M10.2/M10.3/M10.4 and P4 operational access remain NO-GO. Next source-only gated read-only integration readiness, not permission activation.

## 061B — read-only integration composition
See READ_ONLY_WORKSPACE_INTEGRATION.md. Compose exact ticket/owner/origin-bound repository graph, per-operation/vehicle prerequisite guards, cancellable GET, one stage, fault handling and revoke/drain. Operational permitsRead hard deny; no registration, token bridge, actual API request, storage or fleet UI access. Full master listing and numeric history mapping remain blocked. One focused regression source, not run. Next 061C scoped master data projection. All acceptance gates retained.

## 061C — master data references
MasterReferenceCatalog reuses typed minimal reference rows; selected organization and exact scoped vehicle embedded models/types only, reject contradictions, no global listing or real source lookup. Facade stage requires masterRead and vehicleRead; both remain denied. Explicit demo browser, local search/category filters/detail, shared reference fixtures in vehicle and assigned GPS detail, fuel capacity reference shown separately without modifying calibration. 17 paired localization keys. No new tests/dependencies/schema/API activation; NOT TESTED. Next 061D vehicle management read UI.

## 061D — vehicle management read vertical slice
VehicleBrowserSource and route-owned Cubit stage scoped snapshots, explicit exact plate lookup and detail (no duplicate resolution or auto selection); identity/meter guards, revoke and late result rejection. Demo browser from dashboard and inventory; preserve inventory pickers and work entry. Local search/filter, status/model/type/organization/GPS/meter summary, pinned demo tools and fuel links only for exact catalog vehicle. Operational adapter delegates to existing deny-all facade; no mounting, credential bridge, persistence or live calls. 15 paired localization keys. No new tests/dependencies, NOT TESTED. Next 061E GPS browser.

## 061E — GPS device management
Scoped GPS browser observation validates device IDs, group scope and unassigned intersection; exact device-ID vehicle linkage, conflicting/unknown evidence retained. Demo GPS source shares 3 IDs, two sample unassigned candidates, selected vehicle tools links. Route-owned Cubit and local search/status filters/detail, literal external-ID matching from scanner and original scan resolution review. No auto selection or changed local work reference mapping. Operational source unregistered, hard candidate publication gate despite future permission; no real storage, SIM disclosure, config, diagnostics, command or mutation. 14 paired localization keys. No new tests or execution. Next 061F assignment/meter read integration.

## 061F — assignment and meter management
Read source for observation, adjustments and assignment history; demo source uses exact fixed fixture, operational adapter unregistered. Meter + vehicle scoped sequential bracket detects changed assignment/active status, not atomic proof; numeric history mapping still denied. History Cubit refresh, exact ID and scope checks, duplicate rejection, counts/partial coverage. Review existing attachment/detachment/replacement/sync and HM/KM/full meter intents against original baseline without rebasing; specific review status and timestamps. 12 paired localization keys. No new tests/dependencies/schema/live calls or activation; NOT TESTED. Next 061G fuel read integration.

## 061G — fuel calibration integration
Scoped browser source/Cubit, explicit list/detail for selected vehicle, duplicate and exact scope/target checks, list/detail master drift requires refresh; dedicated points observation through existing read source. Shared synthetic snapshots, all demo fuel routes now select calibration record before editor. Original/proposed chart switch with point inspector, correction before/after labels, original snapshot ID/time and completeness warning, guarded route exit. Existing immutable draft and warning/review use cases retained, no rebase or dispatch. Operational adapter unregistered/denied; no durable storage, no real request. 12 paired localization keys, no new tests/dependencies, NOT TESTED. Next 062 operational offline storage and subsequent 063 synchronization; M10 acceptance remains open.

061G chart comparison uses a shared axis extent across original/proposed series and highlights the explicitly inspected point; no interpolation or inferred calibration curve.


## Checkpoint 062A — durable synthetic fuel proposals

Operational storage acceptance remains blocked (M10.2/M10.3, actual native encryption, authorized lease and backend scope). Continue feature-first development by making the existing explicit synthetic calibration editor durable in the isolated legacy demo database only. Schema v4 adds demo_fuel_drafts without modifying existing work, inventory or outbox records; v1–v3 migration is additive. Exact known fixture scope and immutable baseline, bounded canonical proposal payload, atomic compare-and-replace against expected content, and readback on reopen. Successful changes publish only after commit; unconfirmed writes block further edits until reopening. No auto-rebase, original point mutation, delete, real-data migration, operational store registration or sync enqueue. Existing temporary editor remains available when no demo store supplied. ID/EN notices distinguish saved proposals and failed storage. Source only, NOT TESTED; no runtime, analyzer, codegen, dependency resolution or CI. Next 062B: operational storage integration remains gated; proceed only within documented acceptance boundaries; then 063 synchronization.


## Checkpoint 062B — unified account-bound storage lifecycle

See docs/BOUND_STORE_LIFECYCLE_INTEGRATION.md. Added unregistered unified owner/ID/provisioning catalog contract and closed-store lifecycle orchestration with exact forward/reverse checks, reserve-before-key ordering, readback, binding/version sentinel verification and no-create existing path. Four critical fixture regression declarations, NOT TESTED. G-03 orchestration authored; concrete atomic persistent catalog, exclusive native owner/opener/vault and encryption/authorization acceptance remain OPEN. No operational storage, DI, lease, data, API, dispatch or production activation. Next 063 synthetic synchronization integration under existing gates; 062 operational acceptance remains NO-GO.


## Checkpoint 063A — local Sync Center integration

Actual demo composition now reads work sessions, outbox and separate validated fuel proposal summary in one SQLite transaction via readDemoSnapshot; legacy fake repository fallback retained. Sync projection flags completed records without an outbox entry, separately from recorded statuses. Sync Center shows missing-outbox review and completed activity link; saved calibration and proposal counts are not queue entries, with unknown/corrupt summaries reported as unknown, not zero. Explicit local refresh on Sync tab entry and return from its fuel shortcut. No automatic recreation, enqueue, release, claim, transport, server confirmation or device execution. No schema/dependency changes; seven paired ID/EN labels, one focused regression source and existing native regression extended. NOT TESTED. OB-A01–08, M10.2/M10.3 and all operational gates remain OPEN. Next 063B: remaining synthetic sync review workflow and feature integration; actual synchronization remains NO-GO.


## Checkpoint 063B — read-only synchronization review

Sync Center now offers expandable local operation details and combined status/needs-attention filters. Typed integrity issues preserve original status and suppress invalid work joins; only allowlisted status-compatible local reason codes are mapped to labels. Raw reason, payload, receipt and attempt token are not displayed. Show recorded UTC and valid related work identity/update time, hide details while stale/busy, reset expansion on snapshot/filter changes. No retry/release/claim/reconciliation mutation or backend confirmation. Sixteen paired ID/EN keys, two focused regression declarations, no schema/dependency changes. Source only, NOT TESTED. 063A/B synthetic Sync Center source delivered, operational synchronization remains NO-GO under OB-A01–08 and earlier gates. Next 064A remaining integration/source-readiness review, prioritize concrete playable-preview gaps and record unresolved operational work rather than claiming full feature acceptance.


## Checkpoint 064A — targeted source readiness and temporary draft exit protection

See docs/FEATURE_READINESS_REVIEW.md. Source audit of actual preview composition and Git tree confirms no native android/ios, resolved lockfile or generated Dart/l10n/DI sources. Added shared synthetic DemoTemporaryExitGuard for route-owned Vehicle Tools notes (all vehicles) and BAST technical fills, test captures, acknowledgements and demo intent. Busy guard, explicit discard confirmation and current route recheck. No persistence, signature storage, actual finalization, changed countdown policy or dispatch. Four paired ID/EN labels; no schema/dependency/new test sources or execution. NOT TESTED. Next 064B remaining concrete integration/static readiness and local smoke checklist; all operational/release gates remain open.


## Checkpoint 064B — demo resource ownership and local smoke readiness

Added DemoPreviewOwner/Root: explicit work/inventory ownership with value providers, scoped drainable fuel port, initial refresh diagnostics and close admission/drain before DB close. Failed startup closes acquired repository; recovery failure closes its handle. Ordinary inventory close semantics preserved, explicit root closeAndDrain added. Temporary fuel exit reuses shared exact-route guard; persisted fuel drafts can leave when not busy. No new persistence/schema/dependencies or dispatch. ARB key parity checked; no generator/compiler/test execution. See LOCAL_DEMO_SMOKE_CHECKLIST.md (14 scenarios, NOT EXECUTED). Native projects, resolved lockfile, generated sources and local build remain missing/unverified. Next 065 local provisioning/smoke on maintainer MacBook; 066 fix actual runtime findings; operational integration and acceptance still NO-GO. Successful root teardown is not OS process-death protection or a verified operational owner.
