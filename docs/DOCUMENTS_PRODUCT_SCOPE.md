# DOC-01 — FAP & BAST product scope and mock-first development
Decision date: 2026-12-05 (WIB). Baseline: Checkpoint 044 / 8e5a50364436f68e144fea1cb48435f2388a2134.
Sources: user-approved six scope decisions, sop-fap-bast(1).md and mobile-task-fap-bast(1).md supplied in FMS Mobile project. Scope CONFIRMED; actual API discovery OPEN. This checkpoint is planning only; no executable document feature or verified API schema.

## Approved decisions
1. Technical FAP only: read-only server-authorized technical projection/PDF. Never receive or persist commercial fields, contract amounts, payment terms or full unredacted FAP. Related FAP access is scoped independently of BAST. No FAP signature/edit/finalize.
2. Technician finalization of existing BAST after verified eligibility, completed installation, required signatures, handover confirmation and 10-second explicit confirmation.
3. Only fill missing technical fields explicitly allowed by backend policy (candidate fields: No. Unit, No. Mesin, No. Rangka, HM/KM). Preserve populated values and stable row identities, no general edit or inventory mutation. Missing/blank vs zero and HM/KM type/units remain contract questions.
4. Wet signature conditional: require authoritative flag/evidence rules, no fabricated signature or boolean bypass; disabled until verified. Digital canvas primary.
5. Offline cache + permitted explicit PDF export. Server-generated official PDF, authorization for each asset/export, app-private encrypted cache, no silent share/public storage; exported copies leave app control. Technical FAP PDF only, no DOCX/template management. Demo PDF visibly non-official, synthetic data only.
6. Propose atomic finalization: signatures, approved technical fills, handover and finalization in one server transaction with expected revision and idempotency. Proposal, not approved backend API. Three-step documented flow remains reference, dispatch blocked until safe recovery verified.

## Product capabilities and boundaries
Documents is a core feature entered from dashboard (proposed UI placement, not another bottom navigation tab); active DRAFT and completed FINAL BAST lists with filters, scoped list/detail, related technical FAP view, PDF view/cache/export, explicit signature slots (client PIC, technician/company if not already signed, admin-defined extras), fill authorized missing fields, review/handover note, timed confirmation, durable local intent, sync/reconciliation and official QR after server-confirmed finalization. FAP/BAST creation, quota adjustment, full commercial FAP, generic payload editing, delete/reopen, signer configuration, arbitrary signatures, job scheduling/individual assignment engine excluded. Pair lock and FAP status managed by backend; never auto-finalize FAP. FINAL is read-only to technician, even when pair lock false. DRAFT eligibility may depend on parent status; do not infer actual rules.
Installation work session may reference a BAST by stable ID as a proposed optional link; no guessed vehicle ID mapping or mandatory BAST for maintenance/fuel calibration. One FAP may relate to multiple BASTs; do not assume each BAST exactly one unit or all linked units are authorized. Keep work completion separate from document completion; no coupling that loses physical work when document unavailable.
Phone/tablet portrait, actual constraints, light/dark, ID/EN, accessible signature alternatives subject to workflow rules. Existing approved batches 01–05,07,10 unchanged; add Batch 11 as confirmed functional scope / provisional API only. Device Configuration and Secure Commands excluded; diagnostics deferred.

## Mock-first development rules
Use pure Dart typed domain model/ports, Result/Failure/UseCase, feature-first data/presentation, BLoC/Cubit, existing design components and localization. FakeDocumentRepository is an in-process demo implementation injected only into explicit synthetic demo composition (no Dio or mock HTTP backend). No API-shaped DTOs, speculative JSON envelopes, production permission names or real URLs. Domain models are provisional app-owned concepts, not inferred server wire schema. Operational repository unregistered and fail-closed until real contract, encrypted storage, session and entitlements are verified. Do not substitute fake data if live operation fails. Do not connect demo to operational auth, secure vault, real cache or generic demo outbox. Demo can use in-memory state; disclose loss on restart. No real PIC/customer data or real signatures in demo; canvas interaction uses test strokes only, explicit DEMO banner. Any demo PDF/export and verification placeholder must be marked non-official, no real URL/token or credible official QR. Do not add dependencies until actual consumption/compatibility/licensing review.
Suggested domain concepts: TechnicalFap, BastSummary, BastSnapshot (scope, stable identity, opaque revision, technical fields, signer slot definitions and evidence metadata), DocumentAssetRef (versioned artifact metadata), BastLocalDraft (original snapshot + allowed field changes), SignatureCapture (slot and reviewed content revision/fingerprint, capture identity and timestamp, bounded PNG evidence), HandoverIntent (explicit review binding + required signatures + confirmation; no dispatch permission), DocumentAccessPolicy. Do not expose arbitrary raw payload or prices. Store bytes only after encrypted design; no public file or base64 logs. No persistence/security/real signature legal claims from fake repo.

## Demo fixture matrix (proposed, all synthetic)
| Scenario | Expected |
|---|---|
| DRAFT unsigned with technical FAP and PDF sample | View/review and mock local capture |
| DRAFT company already signed, PIC missing | Preserve existing signature, capture missing PIC only |
| DRAFT extra required signer | Block final review until all configured slots complete |
| DRAFT missing technical unit fields | Fill only allowlisted empty values; existing data immutable |
| DRAFT missing cached PDF | Explicit unavailable offline; no invented file |
| DRAFT parent not accessible | No FAP disclosure; blocked if required evidence unavailable |
| FINAL handed over | Read-only, demo verification placeholder only |
| FINAL not handed over / partial outcome | Review/reconcile, not success |
| Revoked scope, unauthorized/cross-document lookup | Deny and discard late reads |
| Revision changed after capture | Preserve draft, block finalization; review/re-sign |
| Network/failure simulation, unknown finalization outcome | No automatic retry; distinguish simulated state |
| Wet signature not supported | Disabled with explanation |
No actual server finalization in demo. May simulate a separately labelled mock response, never mark authoritative backend FINAL. Fixture IDs DEMO-*, fictional client names, no production assets, deterministic failure injection. Do not use real backend account.

## Acceptance gates
Demo: synthetic-only list/detail + related FAP, document read-only/allowed-empty-field behavior, signature slot integrity, local draft and review, 10s monotonic confirmation with reset when review/lifecycle changes, stale and unknown outcome scenarios, no dispatch path, ID/EN dark/light narrow/portrait tests. Existing work flows preserved. PDF demo asset/download UX requires library and asset review; no promise of real offline persistence until encrypted store.
Operational: server-side scope and field projection; authenticated scoped revision/asset binding; authorized export; encrypted storage and key/session lifecycle; durable evidence and recovery; backend conditional update/idempotency/atomicity; no unknown-result retries; official token/hash/readback; real UAT and PDF parity. No actual finalization or backend mutation until these gates are satisfied. Offline capture requires valid session/lease, cached exact revision/content, durable encrypted evidence; local pending is not FINAL. Reopened FINAL invalidates prior approval/QR claims. Signatures may need renewed capture if material content changes; preserve existing evidence for review without automatic carry-forward.

## Revised roadmap
DOC-01 scope baseline complete; Batch 11 API verification deferred (see DOCUMENTS_API_DISCOVERY.md). DOC-02 offline/architecture requirements and demo domain/fixture plan documented provisionally. Resume ESA-09.4C and ESA-10 without disrupting accepted migration. DOC-03A mock domain/repository + deterministic fixtures + document list/detail/technical FAP (explicit demo route). DOC-03B demo PDF/view/cache UX after compatible package and sample asset review. DOC-04A demo signature canvas, technical fill, handover, timed confirmation, in-memory review only. DOC-04B demo scenarios and test sources, no operational activation. These may proceed before M10.2–3. M10.2/3 and DOC-02 operational design review prerequisite to real cache/evidence; M10.4–7 integrate document cache and work refs; DOC-03/04 operational adapters and durable signature drafts only once actual contracts/authorization verified. M10.8–10 DOC-05 typed document outbox, verified atomic finalization/reconciliation; DOC-06 M11–13 official PDF/QR and UAT. Wet signature activation remains conditional. No tests/analyzer/build/codegen/dependency resolution/CI/live API/deployment; user runs local verification later.

Checkpoint 049: DOC-03A read-only mock slice authored (see DOCUMENTS_MOCK_FOUNDATION.md). No PDF availability or persistence claim, no signature/finalization action, no operational API. Next DOC-03B; actual Batch 11 contract remains OPEN.

Checkpoint 050: DOC-03B sample PDF generation/viewer and simulated memory cache/export authored; official backend PDF and durable encrypted assets remain gated. Next DOC-04A. See DOCUMENTS_DEMO_PDF.md.

Checkpoint 051: DOC-04A synthetic draft, strokes, restricted fills and local timed handover intent authored; no official signature or status change, no persistence. HM/KM and wet signature gated. Next DOC-04B. See DOCUMENTS_DEMO_HANDOVER.md.
