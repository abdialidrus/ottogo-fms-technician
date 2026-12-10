# FMS Technician

Offline-first field application for internal TWKA technicians: GPS installation, maintenance and fuel calibration.

**Development preview only. Do not enter real fleet data, identifiers or customer information.** Default launch is locked because production authorization and encrypted account-scoped storage are not yet implemented. Demo mode is explicitly opt-in, stores synthetic records locally and does not contact any backend.

## Local setup (macOS/Linux)
Use the initial FVM pin Flutter 3.44.8 (expected Dart 3.12.2), pending local verification. See docs/TOOLCHAIN.md before provisioning. Dependency lockfile and native Android/iOS directories are not yet generated. The following is a future local setup sequence, not an executed verification.

    git clone https://github.com/abdialidrus/ottogo-fms-technician.git
    cd ottogo-fms-technician
    fvm install 3.44.8
    fvm use 3.44.8
    fvm flutter --version
    fvm dart --version
    bash tool/bootstrap_platforms.sh
    fvm flutter pub get
    fvm flutter gen-l10n
    fvm flutter devices
    fvm flutter run --debug -t lib/main.dart --dart-define=FMS_DEMO_MODE=true

The unflavored legacy preview is restricted to explicit debug mode. Configured entry points require matching native flavors and FMS_API_BASE_URL; native setup is pending (see docs/ROUTING_BOOTSTRAP.md). Use a physical Android device for camera checks. For default locked mode, omit the dart-define. Native bootstrap generates directories only when neither exists. Review and commit the generated native configuration and pubspec.lock after local validation. iOS signing is not configured.

## Current preview
- Work sessions for installation, maintenance and manual fuel measurement.
- Read-only synthetic vehicle and GPS inventory (seeded if empty), search and identifier selection. No official assignment or remote mutation.
- Barcode/QR capture with manual fallback; no lookup or assignment claim.
- Debounced draft autosave, explicit save/resume, local completion and immutable outbox snapshot in one SQLite transaction. Only committed writes survive abrupt termination.
- Provisional structured installation and maintenance documentation, calibration scatter plot and stable local inventory reference snapshots.
- Activity history and read-only sync queue, with no network dispatch.

## Deferred verification
Run fvm flutter analyze --fatal-infos --fatal-warnings, fvm flutter test and native builds only locally when ready. No GitHub Actions. Source has not been compiled or tested. See PROJECT_STATUS.md, HANDOVER.md and docs/ARCHITECTURE.md.

Exact scan resolution uses synthetic local inventory and requires explicit choice for ambiguous sites. Completion rechecks selected inventory snapshots. Native integration tests are under integration_test/; execute manually on a local device later, not on GitHub.

SQLite v3 adds persisted synchronization lifecycle metadata. All demo snapshots remain blocked; no transport or dispatch is installed. See docs/SYNC_PROTOCOL.md.

Sync Center now shows persisted state and attempt counts; activity history supports local search and filters. No send/retry action exists in demo. All verification remains local and deferred.

## Online authentication preview (development only)

    fvm flutter run --dart-define=FMS_AUTH_PREVIEW=true --dart-define=FMS_API_ORIGIN=https://YOUR_DEV_HOST

Do not combine with FMS_DEMO_MODE. Use an authorized development technician account; no secrets in dart-defines. Login/profile/logout only, no inventory or work data access. Every launch requires online login; no token restoration yet. Native secure storage configuration must be verified locally. See docs/AUTH_CONTRACT.md. No live requests or tests were executed during authoring.

Batch 02 master data read adapters and staged download foundation are authored (docs/MASTER_DATA_CONTRACT.md). Synthetic snapshot storage is not registered with the app; no real data cache or offline authorization yet.

Master data tests: test/master_data_contract_test.dart, test/master_download_test.dart and integration_test/master_snapshot_test.dart. Written only, NOT TESTED.

Batch 03 vehicle read adapters and meter request/result contracts authored; no mutation dispatch or live vehicle cache. See docs/VEHICLE_CONTRACT.md.

Vehicle contract and staged download tests authored in test/vehicle_contract_test.dart and test/vehicle_download_test.dart; no execution. Vehicle snapshot store remains an interface pending encrypted operational persistence.

Batch 04 GPS read adapters and bounded candidate download foundation authored; completeness unverified, no operational cache or dispatch. See docs/GPS_DEVICE_CONTRACT.md.

GPS test sources: test/gps_device_contract_test.dart and test/device_download_test.dart. Written only, NOT TESTED.

Phone and tablet/iPad portrait-first support is mandatory; adaptive shell and content foundation authored. Native orientation preferences applied by bootstrap only when generating fresh platform templates. Existing native projects need manual review, not overwrite. See docs/ADAPTIVE_UI.md for OS restrictions and deferred verification matrix.

Adaptive widget test sources: test/adaptive_layout_test.dart (21 viewport/scale cases plus rule, resize and width tests); NOT TESTED.

Batch 05 assignment contract foundation: docs/DEVICE_ASSIGNMENT_CONTRACT.md. Guarded history adapter, intent and result models authored; no mutation dispatch or trusted history-ID resolver yet.

Batch 05 standalone assignment history view and deferred contract/widget test sources authored. Operational routing, durable intents and mutation execution pending.

**Scope update (Checkpoint 018):** Device Configuration is excluded. Existing sensor/config response fields remain read-only. Next API discovery: Batch 07 Fuel Calibration (Batch 06 skipped). See PROJECT_STATUS.md and HANDOVER.md for the current scope and execution gates.

Batch 07 Fuel Calibration: scoped read contracts, snapshot interface, local point draft and mutation payload/result models authored; no operational routing, persistence or dispatch. See docs/FUEL_CALIBRATION_CONTRACT.md.

Batch 07 adaptive local point editor and synthetic deferred contract/widget tests authored; standalone only. No real data persistence, dispatch, or operational route. Batch 08 Device Diagnostics & Maintenance is deferred (Checkpoint 021). Batch 09 Secure Commands is excluded (Checkpoint 022). Batch 10 Offline Synchronization and operational integration are next. Previously approved vehicle-scoped odometer synchronization remains in scope; no arbitrary GPS commands.

M10.1 offline architecture static audit completed (Checkpoint 023). See docs/OFFLINE_ARCHITECTURE_PLAN.md for findings, proposed encrypted storage architecture and operation-specific gates. Next M10.2. Operational app remains locked; no testing executed.

Checkpoint 024: [Engineering standard adoption (ADR-001)](docs/ENGINEERING_STANDARD_ADOPTION.md) is the current target. ESA-01 documented; ESA-02 next, before M10.2. Existing source still uses legacy Provider/sqflite demo; target stack not yet installed or verified. See AGENTS.md for project rules.

Checkpoint 025 (ESA-02): initial FVM pin, SDK constraints, Very Good Analysis with strict typing and FVM-native bootstrap guard authored. Runtime dependencies remain unchanged until their consuming milestones. See docs/TOOLCHAIN.md. No lockfile, resolution, analysis, tests or builds yet; next ESA-03.

Checkpoint 026 (ESA-03): pure Dart core Result/Failure/UseCase contracts authored; 17 mirrored synthetic test cases written, not executed. See docs/CORE_DOMAIN.md. No feature migration or dependency changes yet; next ESA-04.

Checkpoint 027 (ESA-04): secure networking core and fake-adapter test sources authored; Dio ^5.11.1 constraint, not resolved. See docs/NETWORKING.md. Existing adapters unchanged; no live API or verification. Next ESA-05.

Checkpoint 028 (ESA-05): AppConfig, isolated GetIt/Injectable registration and resource ownership authored. See docs/DEPENDENCY_INJECTION.md. Actual dependency resolution and generated injection.config.dart pending local build_runner; analyzer/full suite cannot pass before generation. New DI not wired into legacy main. 11 test cases written, NOT TESTED. Next ESA-06.

Checkpoint 029 (ESA-06): synthetic inventory vertical slice now uses BLoC/Cubit (InventoryCubit), typed Result and single-flight refresh. See docs/STATE_MANAGEMENT.md. Legacy WorkController remains Provider-backed; no duplicate inventory owner. 10 new test cases authored, NOT TESTED. Next ESA-07.

Checkpoint 030 (ESA-07): GoRouter root lifecycle and safe route error, explicit configured entry points, validation and DI ownership authored. Legacy unflavored debug-only preview retained. Native flavors/schemes, generated DI, lockfile and tests pending; all configured launches locked. See docs/ROUTING_BOOTSTRAP.md. Next ESA-08.

Checkpoint 031 (ESA-08.1): synthetic work sessions now use DemoWorkBloc and typed local commit receipts. Direct Provider dependency removed, bloc_concurrency introduced. Existing demo persistence unchanged. See docs/WORK_SESSION_MIGRATION.md. 11 new test cases authored, NOT TESTED. Next ESA-08.2.

Checkpoint 032 (ESA-08.2A): authentication preview migrated to AuthBloc + typed use cases, existing session and HTTP adapter preserved. 9 test cases authored, NOT TESTED. See docs/AUTHENTICATION_MIGRATION.md. Next ESA-08.2B guarded transport parity.

Checkpoint 033 (ESA-08.2B): guarded authentication transport adopted in debug preview; 12 synthetic tests authored, NOT TESTED. No operational access or offline restoration. See docs/AUTHENTICATION_MIGRATION.md. Next ESA-08.3.

Checkpoint 034 (ESA-08.3): six master-data read contracts migrated to guarded typed foundation; snapshot staging only, no operational persistence. 13 synthetic tests authored, NOT TESTED. See docs/MASTER_DATA_MIGRATION.md. Next ESA-08.4.

Checkpoint 035 (ESA-08.4): guarded vehicle/GPS read migration authored; eight GET contracts, typed staging, GPS completeness unverified. 14 test cases authored, NOT TESTED. See docs/VEHICLE_GPS_MIGRATION.md. Next ESA-08.5.

Checkpoint 036 (ESA-08.5): guarded assignment history and local assignment/meter intent use cases authored, 15 tests written, NOT TESTED. No mutation dispatch or durable storage. See docs/ASSIGNMENT_METER_MIGRATION.md. Next ESA-08.6.

Checkpoint 037 (ESA-08.6): guarded fuel reads and in-memory typed draft/Cubit review authored; standalone adaptive panel, 14 test cases written, NOT TESTED. No mutation dispatch or durable storage. See docs/FUEL_CALIBRATION_MIGRATION.md. Next ESA-08.7.

Checkpoint 038 (ESA-08.7): typed demo scan resolution and read-only Sync Center projection authored, 12 tests written, NOT TESTED. No dispatch or durable storage change. See docs/SCANNER_SYNC_MIGRATION.md. Next ESA-08.8.

Checkpoint 039 (ESA-08.8): targeted architecture review and corrective refactors authored. ESA-08 source milestones 9/9; local acceptance OPEN. See docs/ESA08_ARCHITECTURE_REVIEW.md for retained legacy and known debt. Next ESA-09.1 design foundation. No runtime verification.

Checkpoint 040 (ESA-09.1): Material 3 visual foundation with light/dark system theme, semantic colors and tokens authored. Six tests written, NOT TESTED. See docs/DESIGN_SYSTEM.md. Next ESA-09.2.

Checkpoint 041 (ESA-09.2): eight reusable presentation components authored; 14 widget test cases written, NOT TESTED. See docs/DESIGN_SYSTEM.md. Next ESA-09.3 localization.

Checkpoint 042 (ESA-09.3): ID/EN native localization foundation and safe startup/error shells authored. 12 tests written, NOT TESTED; actual gen-l10n output pending. See docs/LOCALIZATION.md. Next ESA-09.4 consumer migration.

Checkpoint 043 (ESA-09.4A): authentication and dashboard localization/component consumers authored; six tests written, NOT TESTED. Feature localization still in progress. Next ESA-09.4B.

Checkpoint 044 (ESA-09.4B): field inventory/activity/scanner/sync consumers localized, five test cases written, NOT TESTED. Next ESA-09.4C.

Checkpoint 045 (DOC-01): FAP/BAST scope confirmed; Batch 11 API discovery provisional, mock-first synthetic development approved. See docs/DOCUMENTS_PRODUCT_SCOPE.md and docs/DOCUMENTS_API_DISCOVERY.md. No runtime feature yet. Resume ESA-09.4C and ESA-10, then document demo slices; operational integration gated by API/storage/session/outbox verification.

Checkpoint 046 (ESA-09.4C): localized work editor, fuel workspace/panel/chart, typed issues/warnings and work completion confirmation authored; six tests written, NOT TESTED. Next ESA-10, then mock Documents per approved scope.

Checkpoint 047 (ESA-10A): mandatory local verification source and nine fixture test methods authored; no execution. See docs/LOCAL_VERIFICATION.md. Next ESA-10B native validator, then DOC-03A.

Checkpoint 048 (ESA-10B): development native build validator and 19 additional tooling fixture methods authored, NOT TESTED. See docs/NATIVE_BUILD_VALIDATION.md. ESA source authoring complete; local provisioning and acceptance OPEN. Next DOC-03A mock Documents.

Checkpoint 049 (DOC-03A): synthetic read-only FAP/BAST domain, fake repository, demo dashboard/list/detail and localization authored; 17 tests written, NOT TESTED. See docs/DOCUMENTS_MOCK_FOUNDATION.md. PDF/signatures/operational integration pending. Next DOC-03B.

Checkpoint 050 (DOC-03B): synthetic PDF generation/viewer, route-memory cache and export simulation authored; 10 tests written, NOT TESTED. See docs/DOCUMENTS_DEMO_PDF.md. Next DOC-04A signature and handover demo.

Checkpoint 051 (DOC-04A): synthetic signature canvas, restricted fields and local handover intent with monotonic 10-second review authored; 10 tests written, NOT TESTED. Next DOC-04B. See docs/DOCUMENTS_DEMO_HANDOVER.md.

Checkpoint 060A: feature-first manual preview roadmap (docs/PLAYABLE_PREVIEW_ROADMAP.md). Dashboard now opens the synthetic fuel point editor with local add/correct/discard, chart and static fixture review. Edits reset when route closes; no persistence or network. No actual local launch verified. Full quality/security gates remain mandatory before operational use.

Checkpoint 060B: dashboard Vehicle Tools preview supports two fabricated vehicle snapshots, GPS assignment history, local attachment/detachment/replacement/odometer-sync intent notes and HM/KM observations with baseline comparison. No backend or outbox; notes reset when leaving the page. Manual preview verification deferred until feature completion at maintainer request.

Checkpoint 060C: demo inventory, vehicle tools and fuel calibration share two sample vehicle identities. Vehicle detail links to pinned tools, per-unit fuel editor and prefilled work sessions; dashboard offers fuel vehicle selection. Existing demo inventory preserved. No actual backend, runtime verification or new tests.

Checkpoint 060D: optional existing BAST review after known local installation completion or from completed activity detail. Explicit document selection carries work/document revision context for the in-memory review; does not alter documents or persist a link. Signature and timed review gates retained. NOT TESTED.

Checkpoint 060E: draft autosave failure handling and exact local revision recovery, completion summary and inline validation, local dashboard statistics and activity sort/filter shortcuts. NOT TESTED; no new automated test sources.

Checkpoint 060F: demo settings offer system/light/dark and system/Indonesian/English, reset defaults, and explicit temporary scope. Dashboard work-first layout, grouped tools, inventory tab refresh and translated assignment history. No new dependencies or schema changes. NOT TESTED.

Checkpoint 060G: demo full meter update proposal, static meter adjustment history, explicit sample GPS selection and GPS Detail work entry. No actual server mutation or eligibility claim. NOT TESTED.

Checkpoint 061A: Auth Preview can review organization/group context from the returned profile; conflicting or incomplete organization identities and ambiguous groups block selection. Selection is ephemeral, not authorization; no new endpoint calls or operational activation. NOT TESTED.

Checkpoint 061B: private guarded read-only workspace composition for organization detail, vehicles, GPS, meter, fuel and history. Deny-all policy and mapping guard preserved; not registered or tested.

Checkpoint 061C: scoped master reference projection and demo browser, shared vehicle model/type and GPS source references, model capacity display only. No global listing, operational activation or real request. NOT TESTED.

Checkpoint 061D: vehicle browser with local search/filter, explicit exact plate lookup, vehicle/GPS/meter detail and demo tools/fuel shortcuts. Operational source authored but unregistered and denied. NOT TESTED.

Checkpoint 061E: GPS browser, read-only device detail, exact external-ID search and scan review, unassigned candidate and observed relationship filters. Operational candidate publication remains blocked. NOT TESTED.

Checkpoint 061F: refreshable assignment/adjustment history, local intent re-review and scoped read observation source; no dispatch or operational activation. NOT TESTED.

Checkpoint 061G: fuel calibration list/detail, explicit selected record, original/proposed chart and point comparison, local draft review via same source, warning before discarding temporary edits. Operational source unregistered. NOT TESTED.

061G chart comparison uses a shared axis extent across original/proposed series and highlights the explicitly inspected point; no interpolation or inferred calibration curve.
