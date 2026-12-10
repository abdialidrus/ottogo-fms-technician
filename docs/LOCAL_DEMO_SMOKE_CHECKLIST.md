# 065 — Local demo provisioning and manual smoke checklist

Prepared in 064B; NOT EXECUTED. Run only on the maintainer's MacBook in an exclusive checkout, with fabricated data, explicit unflavored debug mode and no FMS credentials. This is not operational UAT.

## Provisioning (stop at the first error)

1. Review git status, current branch and local changes. Fast-forward main only if appropriate; no reset/force. Check TOOLCHAIN.md and NATIVE_BUILD_VALIDATION.md.
2. Provision FVM 3.44.8; verify actual Flutter 3.44.8 and Dart 3.12.2. If unavailable, capture diagnostic; no silent SDK substitution.
3. If BOTH native directories absent, run bash tool/bootstrap_platforms.sh. Inspect generated IDs, permissions, platform requirements and orientation. Never overwrite partial/existing directories.
4. Run fvm flutter pub get, review real lockfile and native dependencies/licenses. Run fvm flutter gen-l10n, then fvm dart run build_runner build. Review actual generated output. No fake artifacts, overrides or delete-conflicting-outputs.
5. Run fvm flutter devices and fvm flutter run --debug -t lib/main.dart --dart-define=FMS_DEMO_MODE=true -d ACTUAL_DEVICE_ID (replace placeholder). No flavor, auth flag, production origin, signing release or live requests.

## Manual journeys (record PASS/FAIL/BLOCKED, exact device/OS, commit, steps and observed result)

| ID | Scenario | Expected |
| --- | --- | --- |
| D01 | Default launch without flags, then explicit demo launch | Locked default; demo shows synthetic banner, no login or network |
| D02 | Open master, vehicle and GPS browsers; search and inspect sample records | Explicit selection; matching sample scope; no inferred assignment eligibility |
| D03 | Scanner matching, cancel and manual selection | No auto selection; unknown/ambiguous results reviewed |
| D04 | Installation draft save, exit, restart, resume, complete | Revision preserved; immutable completed record and one blocked outbox |
| D05 | Maintenance and fuel measurement, invalid/missing input | Validation prevents invalid completion; separate work records |
| D06 | Vehicle Tools HM/KM/full meter, attach/detach/replace/odometer intent | Original unchanged; re-review; cancel exit retains notes; confirm exit discards notes |
| D07 | Fuel points add/correct/discard, chart comparison, reopen and restart | Only local proposals persist; original unchanged; no queue entry |
| D08 | Completed installation opens selected BAST and technical FAP | Exact selected context; no automatic mapping/acknowledgement |
| D09 | BAST test strokes/technical fills, review countdown, background/return and exit | Countdown invalidated as appropriate; cancel exit keeps draft; no official FINAL/signature |
| D10 | Demo PDF | Non-official synthetic artifact; native viewer functions or record blocker |
| D11 | Activity and Sync Center | Work/outbox visible, saved fuel counts separate, review filters/detail; no dispatch |
| D12 | Change theme/language; phone and tablet portrait | Existing routes remain usable, no overflow; preferences temporary |
| D13 | Local refresh, airplane mode, restart | Demo continues offline, no live API; retained local work and fuel proposals |
| D14 | Busy exit and root teardown in controlled local fixture | No premature close of admitted DB operations; errors sanitized; no reset |

Use separate controlled fixtures for corruption, interrupted claims and native teardown; do not modify normal user records to manufacture outcomes. No real credentials, customer data, signatures or live API. Full quality gate and security/operational gates remain required after smoke. Report actual build/test evidence only. A failed or unavailable platform is BLOCKED, not PASS. 
