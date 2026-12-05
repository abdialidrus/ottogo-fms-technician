# ESA-02 — Toolchain and project foundation

Status: source/configuration authored, NOT VERIFIED on FMS. Baseline 826d20d5d693d1893ad3c1d5ab8860d376bc62d5. Adopted reference: user-supplied Flutter Mobile Engineering Standard v1.0, sections 2, 3, 8, 11, 13. Existing app remains locked by default; no feature or API behavior changes.

## SDK and dependency strategy

- Initial exact Flutter pin: 3.44.8 in .fvmrc; expected bundled Dart 3.12.2; pubspec constraints ^3.12.0 and Flutter >=3.44.8. FVM 3.2.1 is the HSE reference, not a verified installed tool here. Pin is selected from the supplied reference pending FMS local verification, not claimed latest.
- All project Flutter/Dart commands use FVM. Ignore .fvm/ machine-specific SDK links, track .fvmrc, pubspec.yaml and actual pubspec.lock when generated. No lockfile fabricated or ignored.
- Adopt very_good_analysis ^10.3.0, enable strict-casts, strict-inference and strict-raw-types. Existing code will likely require lint/typing remediation; no suppressions, no claimed clean analysis. Do not change business semantics just to satisfy a lint.
- Keep existing runtime constraints at ESA-02, including Dio ^5.4.0 until ESA-04, Provider and sqflite for legacy synthetic preview, secure storage, scanner, uuid and path. Resolve and review the real combined dependency graph at each change. No operational second state owner or plaintext production database.
- Introduce baseline packages when actual code consumes them, following the manifest plan below. Do not introduce generated references until generation is possible or explicitly record build-blocking pending generation. Do not manually author generated files.
- No dependency_overrides. Package versions below are references, not resolutions or compatibility claims. Verify pubspec.lock changes, package licensing, maintenance, native requirements, security and transitive impact on developer workstation. No dependency change from a verification script.

| Stage | Planned direct packages / mechanisms | Reference version |
| --- | --- | --- |
| ESA-02 | very_good_analysis | ^10.3.0 |
| ESA-03 | native Dart Result/Failure/UseCase; meta only if directly imported | ^1.18.0 |
| ESA-04 | dio | ^5.11.1 |
| ESA-05 | get_it, injectable; build_runner, injectable_generator (dev) | ^9.3.0, ^3.0.0; ^2.15.1, ^3.1.3 |
| ESA-06 | bloc, flutter_bloc, bloc_concurrency | ^9.2.2, ^9.1.2, ^0.3.1 |
| ESA-07 | go_router | ^18.1.4 |
| ESA-08 | retire provider once all imports/consumers/tests migrated | no premature removal |
| ESA-09 | flutter_localizations, intl, gen-l10n | SDK, 0.20.2 |
| M10.2 | drift, drift_dev and separately reviewed encrypted SQLite engine | no speculative version |
| As needed | freezed/json_serializable or device plugins | evaluate when consumed |

## Local provisioning (not executed)

When ready, use a clean exclusive checkout. FVM must already be installed; do not auto-upgrade the global toolchain. Review before running:

    fvm --version
    fvm install 3.44.8
    fvm use 3.44.8
    fvm flutter --version
    fvm dart --version

Check exact Flutter/Dart, inspect .fvmrc and working tree for unexpected changes. FVM install/use are explicit provisioning actions that may download the SDK and update project-local configuration; not part of verification.

    fvm flutter pub get
    git status --short
    git diff -- pubspec.yaml .fvmrc analysis_options.yaml

Review actual generated pubspec.lock and commit it intentionally (application repo). If resolution fails, capture diagnostics; do not fake lockfile, override package constraints or silently change SDK. Later routine verification uses fvm flutter pub get --enforce-lockfile if supported, not unrestricted upgrades. Native and generated files must also be tracked per accepted generation policy when available.

## Native platform setup

Current tree contains no android/ios directories. Updated tool/bootstrap_platforms.sh requires provisioned FVM SDK and exact version, refuses existing directories or symlinks, uses fvm flutter create --no-pub, preserves existing camera/internet and portrait preferences and Android allowBackup=false. It is a one-time local authoring helper, not verification or fully configured release project. It creates both platform directories; partial copy on filesystem failure is possible, so inspect results before retrying; never auto-delete existing directories.

    bash tool/bootstrap_platforms.sh

Review actual generated Android Gradle/JDK/SDK/NDK/min SDK and plugin requirements; iOS Xcode/deployment target/SwiftPM or CocoaPods as applicable. Do not blindly copy HSE reference min API 24/iOS 15, toolchain or identifiers. Confirm supported technician devices and application identifiers before distribution. Current template org id.ottogo and project name are legacy candidate values, not accepted distribution identities. Native flavors and matched development/staging/production entrypoints belong to ESA-07. Preserve camera permission, privacy description, Android backup restrictions, and verify iOS keychain/file protection before operational persistence. Modern Android and iPadOS may ignore portrait lock; test usable constraints, not forced rotation. No production signing, no live endpoints, no native generation performed here.

## Deferred local acceptance

Once alignment source is ready, run pinned dependency resolution, actual generators only when configured, format check, strict analyzer, full unit/widget suite and relevant integration/native tests on the user's laptop. ESA-10 will provide audited local verification/build entrypoints. No CI, no test/build/analyzer executed by assistant. Pending: exact SDK provisioning, dependency resolution/lockfile, lint remediation, codegen, native setup, physical-device acceptance. Existing source and tests preserved. Operational authorization, storage encryption and mutation gates unchanged.

Next ESA-03: implement pure Dart Result/Failure/UseCase contracts and tests (write only).

Checkpoint 029: bloc ^9.2.2 and flutter_bloc ^9.1.2 added for InventoryCubit; bloc_concurrency remains deferred to an actual event workflow. No resolved lockfile. Provider retained for remaining WorkController consumers only.

Checkpoint 030: go_router ^18.1.4 introduced; see ROUTING_BOOTSTRAP.md for native flavor/scheme plan and configured-entry commands. Actual native platform source remains absent and must be generated/reviewed locally.

Checkpoint 031: bloc_concurrency ^0.3.1 introduced for DemoWorkBloc sequential event bucket; direct Provider constraint removed after consumer migration. Actual transitive graph/lockfile pending.

Checkpoint 042: added SDK flutter_localizations and intl ^0.20.2, flutter.generate=true, l10n.yaml. Real fvm flutter gen-l10n output under lib/l10n/generated must be generated and reviewed locally; generated imports unresolved until then. No lockfile or generated source fabricated. See LOCALIZATION.md.

Checkpoint 047: mandatory local verifier authored (scripts/verify.sh). Requires reviewed committed real lockfile and generated sources; see LOCAL_VERIFICATION.md. No local execution. ESA-10B native validator next.

Checkpoint 048: scripts/verify-builds.sh authored, requires reviewed scripts/native-build-identities.json (example placeholders rejected) and native setup; see NATIVE_BUILD_VALIDATION.md. No native generation/build or real dependency resolution.

Checkpoint 050: pdf 3.13.1 and pdfx 2.11.1 exact candidate constraints consumed by synthetic PDF code. Review real lockfile, licenses/transitive dependencies and native toolchain compatibility locally. No package resolution or native execution.
