# ESA-10A — Mandatory local quality gate
Checkpoint 047. Source authored, NOT TESTED. Based on Flutter Mobile Engineering Standard v1.0 §12–13.1. Bash wrapper + Python 3 standard library implementation selected to support macOS system Bash, path spaces, structured LCOV and content snapshots. No extra Flutter dependency. No GitHub Actions.

## Provisioning before verification (explicit actions; not executed)
Use exclusive checkout. Review TOOLCHAIN.md and ROUTING_BOOTSTRAP.md. Install FVM if needed, provision exact Flutter 3.44.8 and bundled Dart 3.12.2; explicitly run pinned pub get and review lockfile, gen-l10n and build_runner build; review generated output and commit real lockfile and generated source. Do not use delete-conflicting-outputs or hand-authored generated output. Current repository lacks these prerequisites. No source suppression or dependency overrides; strict analyzer/format debt expected. Native generation/flavors are separate ESA-10B gate.

## Interface
    ./scripts/verify.sh
    ./scripts/verify.sh --randomize-seed 20261130
    ./scripts/verify.sh --help
    python3 -m unittest discover -s scripts/tests -v
All commands are to be run on user's MacBook. Script resolves repository root, rejects unknown arguments and invalid seeds, does not install SDK or upgrade dependencies. FVM version JSON must match exact .fvmrc and adopted Dart 3.12.2. Requires clean committed manifest/lockfile/config/ARB/generated outputs and tracks file inventory (including ignored new outputs); ordinary source changes allowed. Detects content/Git drift after each successful stage, preserves changes and stops. Required generated paths explicitly listed. No staging or repair. No CI/live API. Standard sequence: enforce lockfile, gen-l10n, build_runner, check-only format lib/test, fatal analyzer, full suite coverage, optional additional randomized suite, Git diff checks. No skip or retry. Commands and actual exit codes retained.
LCOV previous expected file moved to unique same-filesystem evidence directory before normal run; fresh file required, LF/LH cross-checked against DA lines and duplicate/malformed/out-of-lib sources rejected. Non-line metadata not validated. Report overall, handwritten, generated separately; list unrecorded lib sources, no arbitrary percentage gate. On failure preserve current artifact and restore old if possible; retain normal suite copy when randomized run requested. Never flutter clean. Evidence directories require explicit user cleanup. A successful gate does not establish runtime or production readiness.

## Limitations and next steps
Nine fixture test methods authored for seed, LCOV, backup/recovery, protected drift and symlink coverage; NOT RUN. Actual CLI root/external invocation and command-log failure injection tests still needed; ESA-10B will add these and native build validator, including native metadata and fresh artifact recovery. This script has worktree-specific cooperative lock only, not manual writers or other processes; no SIGKILL/power-loss recovery. Protected generated scope is known existing l10n and Injectable, extend explicitly when Drift or additional generators added. Ordinary source changes during execution and transient modifications restored before comparison are not detected; use exclusive checkout. Enforce-lockfile and actual Flutter flags/package resolution not validated; full local acceptance remains open. No test, analyzer, generation, dependency resolution, build or shell fixture execution in this checkpoint.

Post-authoring review: recovery now activates only after the previous artifact has been successfully moved (or no prior file existed); a failed backup rename cannot cause recovery to move the original evidence. Failed commands also perform a diagnostic protected-state check without replacing the primary nonzero command exit. Ninth fixture method covers failed backup movement. NOT TESTED.

Checkpoint 048: native validator and shared cooperative lock authored; 14 native fixture methods and 5 real Bash/fake-FVM command-log fixture methods added. See NATIVE_BUILD_VALIDATION.md. All fixture and application tests NOT TESTED; actual provisioning remains required.

## Checkpoint 053G — Drift generation protection
Protected and required inputs now include lib/core/storage/data/candidate_schema.drift and candidate_schema_database.g.dart. The latter must be actually generated, reviewed and committed before verify.sh or the shared native validator; no placeholders. Two additional CLI fixture sources assert missing output blocks before SDK and changed output blocks after build_runner before format. NOT TESTED. See STORAGE_ACCEPTANCE_REVIEW.md.

## Checkpoint 055C — master bundle generation protection
Required/protected inputs now also include lib/features/master_data/data/master_bundle_schema.drift and master_bundle_database.g.dart. Generate actual outputs locally and intentionally review/commit; no placeholders. Two new CLI fixtures exercise missing output and generator drift before format. Existing M10.2 generated protection unchanged. See MASTER_DATA_SCHEMA_FOUNDATION.md. All NOT TESTED.

## Checkpoint 056C — inventory schema generation protection
Required/protected inputs also include lib/features/inventory/data/inventory_candidate_schema.drift and inventory_candidate_database.g.dart. Review/commit actual generator outputs locally, never placeholders. Two new CLI regression methods cover missing generated output and generation drift. M10.2 and M10.4 protections retained. See INVENTORY_SCHEMA_FOUNDATION.md. NOT TESTED.

## Checkpoint 057C — fuel calibration schema generation protection
Required/protected inputs also include lib/features/fuel_calibration/data/fuel_candidate_schema.drift and fuel_candidate_database.g.dart. Actual generator output must be reviewed/committed locally; no placeholders. Two added CLI regression methods cover missing generated source and generator drift. Prior three schema protections retained. See FUEL_CALIBRATION_SCHEMA_FOUNDATION.md. NOT TESTED.

## Checkpoint 058C — work record schema generation protection
Required/protected inputs also include lib/features/work_sessions/data/work_candidate_schema.drift and lib/features/work_sessions/data/work_candidate_database.g.dart. Generate actual output locally and review/commit; no placeholders. Two CLI regression sources check missing output and generator drift. Prior four schema protections retained. See WORK_RECORD_SCHEMA_FOUNDATION.md. NOT TESTED.

## Checkpoint 058H — work record consolidated review
See WORK_RECORD_ACCEPTANCE_REVIEW.md for focused work suites, 115 intended candidate Dart +2 CLI declarations, 11 legacy work declarations and explicit provisioning/verification checklist. All NOT TESTED. Generated source/lockfile/native prerequisites remain absent. No change to verifier protection or dependency policy.
