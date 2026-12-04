# Batch 11 — Documents (FAP & BAST)
Status: PROVISIONAL / actual OpenAPI or Postman documentation unavailable. Source: mobile-task-fap-bast(1).md §1–3 and SOP supplied by user. User explicitly requested dummy data until API documentation arrives. No actual request/response observed. Do not implement speculative network calls, DTOs, endpoint discovery by probing or real permission checks from these notes.

## Documented routes (brief, not independently verified)
| Method | Path | Auth per brief | Intended usage |
|---|---|---|---|
| GET | /api/documents?docType=BAST | JWT | BAST list; status=DRAFT or FINAL mentioned |
| GET | /api/documents/{id} | JWT | Detail, parent reference, payload, pair lock, token/hash |
| PUT | /api/documents/{id} | JWT | Save signatures/allowed missing technical fields on DRAFT |
| PATCH | /api/documents/{id}/status | JWT | status=FINAL |
| PATCH | /api/documents/{id}/signing | JWT | Signing/handover flags + note |
| GET | /api/public/documents/verify/{token} | Public, no JWT | Optional public verification |
The brief names Swagger System - Documents, dev-yudha, customer_documents migration, document_fap/document_bast read/update. Deployment, actual permissions, roles, allowed field changes and entitlement keys unverified. Never assume generic update permission authorizes all changes. No real API requests performed. Existing approved API batch counts are unchanged; these six are brief references only.

## Known field hints, not DTO definitions
List: documentNumber, parent FAP number, company, site, unit count, signing status. Detail: status, sourceDocument, pairFinalized, payload, verificationToken, contentHash. BAST payload opening.locationName/locationAddress/date, party1.companyName/name/roleTitle/address, vehicles (unit/make-model/engine/chassis/HM/KM/note), handover.serviceText or party2.serviceSummary. Signatures: leftSignatureDataUrl, leftName, rightSignatureDataUrl, extraSigners, party1/party2 names as appropriate. Recommended PNG Data URL width 360–600 px, white/transparent background (brief; actual accepted limits unknown). Documented status mutation {status: FINAL}; signing mutation {clientSigned: true, companySigned: true, handedOver: true, handedOverNote: ...} when handover confirmed. No inferred required/nullable fields, numeric precision, ID namespace, nested object shape, enum values beyond stated DRAFT/FINAL and HANDED_OVER reference, response envelope/status code, signer slot identity, schema version or content canonicalization.
Brief says full payload PUT then status PATCH then signing PATCH. Do NOT implement this blindly; partial update, concurrent edits, pair-lock and data minimization hazards. The user approved proposing atomic finalization; no invented endpoint path. Public verification must use separate no-bearer guarded client, exact trusted origins and token handling; no automatic navigation from arbitrary URL.

## Open discovery checklist when documentation arrives
P0 (blocks operational reads/cache):
- Auth/RBAC: actual technician grants per document, org/group/assignment eligibility, field-level permissions, parent FAP access, offline entitlement and revocation; server enforces read/download/export independently. Negative auth examples (401/403/404, cross-scope).
- BAST list/detail: request and exact success/error envelopes, pagination/filter/sort/coverage, ID namespace, timestamps/offsets, nullable/missing fields, stable vehicle-row and signer identities, source FAP reference, status transitions including FINAL without handover, pair lock, revision/ETag or equivalent.
- Technical FAP read: server-side allowlist/redaction of structured content AND PDF; exact endpoint, scope, document status, revision. Never download full FAP for client-side redaction.
- PDF: official BAST/technical FAP asset download route(s), content type, length/range/redirect policy, authentication, cache/version/checksum, filenames, expiry, export permission, DRAFT watermark and FINAL generation consistency; safe local renderer and size/memory constraints. No guessed endpoint.
P0 (blocks writes):
- Allowed missing fields: authoritative allowlist, blank/null/zero semantics, units/range, stable row IDs; server conditional fill only; preserve nonempty fields, not a general edit.
- Signers: required slots and immutable IDs, existing/wet flags and evidence, signer identity/roles, names, payload validation, PNG limits and accepted format, replacement/re-sign policy, privacy and audit; do not equate flags with identity or consent.
- Atomic finalization proposal: expected revision/content binding, allowlisted edits only, signature slot evidence, confirmation/handover, client operation identity/idempotency, transaction rollback, auth checks, version/lock and receipt/readback. Actual API path/schema decided by backend. If declined, define verified staged transitions and reconciliation per step; no compensation or blind retries.
- Concurrency/failures: stale revisions, concurrent technicians/admin edits, duplicate request, timeout/unknown outcome, partial FINAL without handedOver, reopen/finalize again, error responses incl 409/412/422/429 if supported, receipt attribution. Need evidence that prior request definitely not applied before any retry.
P1:
- Verification QR official host/URL, token issuance, token expiry/revocation after reopen, hash canonicalization, public response data minimization, final PDF readback, token security and no JWT. Public scan optional, not secure-command scanner.
- Wet signature evidence/attachment rules, optional physical-document confirmation, allowed content and limits; do not activate without contract.
- Audit and retention, export controls, native files/backup handling, legal signature evidence wording; no claim certified e-signature based on canvas/hash.

## Mock contract
Use typed fake repository operations (list, read selected BAST, read authorized technical FAP, read demo asset, local draft/review simulation). Not fake backend endpoint schemas. Synthetic fixtures only, no authenticated origin or network transport. Never issue actual public verification token or canonical final document; demo results labelled simulated. The application must preserve local vs server state distinction, regardless of how successful the fake workflow looks.
Actual API discovery resumes on receipt of Swagger/OpenAPI/Postman and representative success/error samples, using existing batch discovery method. Record each verified endpoint's exact response shape, status, query/payload fields, identity/authorization and uncertainty; update domain mapping only after review. No activation based on brief alone.
