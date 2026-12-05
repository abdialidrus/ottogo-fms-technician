# DOC-04B.3 — Demo acceptance preparation

Checkpoint 052C. Static review and source changes only; runtime acceptance OPEN / NOT TESTED. Baseline cd532ac0d5ed4a14ec00dfd9458d9a085d24b6bb.

## Findings and bounded corrections

- Editor-owned Cubit previously relied on widget lifetime; replacement detail in the same widget slot could retain the previous owner. Key the provider by exact detail object. New editor drops in-memory captures and acknowledgements; no persisted data.
- Countdown polling could miss route coverage between ticks. Subscribe to ModalRoute.isCurrentOf during dependency changes and reset on observed loss of current route; also require foreground/current for enabled confirmation. This is not an attestation of uninterrupted visibility: navigation changes that never reach a dependency rebuild or timer observation are not proven covered. Actual OS/app/route behavior needs tests.
- Canvas now has explicit localized semantics container/hint; no accessible alternative to drawing is asserted. Real screen reader/stylus/multitouch tests remain needed.
- Workflow fixture scroll helper starts a downward search from top only for unbuilt targets, otherwise ensures visibility. Corrected reopened scenario test title: existing recorded observations remain, fresh local capture is not necessarily required.
- Added six workflow widget cases (3 portrait canvas/semantics, lifecycle stale capture, replacement detail, covered route) plus five list/detail admission cases. Existing tests retained; 11 additional test cases, NOT TESTED.

## Targeted static boundary review

Reviewed main.dart, app/legacy_preview.dart, app/config/bootstrap_policy.dart, app/bootstrap.dart, app/app.dart, app/di/network_module.dart, presentation/app.dart, documents_page.dart, demo_handover_page.dart, demo_signature_canvas.dart, demo_pdf_panel.dart and the previously reviewed synthetic PDF generator/domain contracts. Default launch locked; demo opt-in only through unflavored debug policy; auth preview returns before synthetic composition; configured bootstrap rejects preview flags and ConfiguredApp remains locked. Legacy demo is the inspected composition that supplies fake read use cases, PDF loader/renderer and enableDemoHandover:true; default flag false and eligible detail required. No new dispatch, real signature, official PDF/QR, network, persistence or storage integration. PDF panel export only reports simulation; native plugin temp-file behavior and actual output unverified. This is a targeted source trace, not whole-tree security audit or build proof. Unknown-outcome rehearsal remains unwired and not an interactive demo feature; actual re-sign policy and authoritative receipt contract open.

## Local acceptance checklist (all NOT TESTED)

1. Provision actual FVM SDK, resolve dependencies and review licenses, generate DI/localization and native projects/flavors per TOOLCHAIN and verification docs; commit real outputs only.
2. Run check-only formatter, strict analyzer, full tests and optional seeded run; fix scoped failures, review actual LCOV. Existing authored source may have lint/compile/test failures.
3. Verify demo on 320/390dp phones and 768/1024dp tablets, portrait, ID/EN, light/dark, 1x/1.5x/2x, dialog action overflow and scroll, actual constraints, disabled controls, tap targets and semantic names. Check TalkBack/VoiceOver and keyboard/focus independently; drawing alternatives await approved workflow.
4. Review countdown at 9.999s/10s, cancellation, background, rapid overlay/pop, route replacement, capture interrupted by lifecycle/navigation and duplicate taps; verify original recorded signatures unchanged. Verify draft lost when editor closes, no actual signature evidence, no real data entry.
5. Exercise read-only FINAL/partial FINAL, independently denied FAP, wrong document/revision, revoked grant fixture and unknown-outcome scenarios. Domain rehearsal must never be interpreted as receipt or retry authority; interactive scenario UI not implemented.
6. Render both pages of synthetic BAST/FAP locally on Android/iOS: DEMO watermark/footer, no local strokes/official token, technical-only projection, page/zoom/cache/export simulation, native resource and temporary file behavior. Verify no public export, no backend dispatch.
7. Verify configured and default locked launch, explicit unflavored debug demo only, separate auth preview; regression on original work flows. No live API/CI/deployment.
8. Run development native build validator after prerequisites, document actual artifacts and physical device results separately. All operational gates remain closed until encrypted storage, session/lease and real API contracts validated.

DOC-04B planned source preparation complete (not accepted); next M10.2 encrypted offline storage foundation, beginning with engine/compatibility/key lifecycle research and ADR before dependency or DB wiring. No operational data or plaintext fallback. Remaining DOC-04 acceptance debt stays open, not waived.
