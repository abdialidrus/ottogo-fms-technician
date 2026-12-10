# 062B — Unified account-bound storage lifecycle (source only)

Baseline: 8272b902925b1016d140b24c1273b209892a4b7e. Scope: G-03 orchestration and contract remediation, not operational acceptance. The previous bare-ID ClosedStoreLifecycle and BoundStoreVerifier remain untouched for existing fixture tests. No operational DI registration.

BoundStoreCatalog defines one atomic insert for the exact AccountStoreBinding (environment + canonical API base + account ID + opaque store ID) with CatalogPhase.provisioning, and one exact-binding compare-and-set to verifiedClosed. A real catalog must enforce durable uniqueness on both owner tuple and store ID, no overwrite/reuse, version/key reference policy and fail-closed ambiguous writes. Forward/reverse checks are consistency checks, not a substitute for actual atomic persistence or cross-process exclusivity.

BoundStoreLifecycle:
- Existing verification never allocates a new store ID, key, or file; missing/mismatched catalog, incomplete provisioning, missing/locked key and foreign sentinel block.
- New provisioning checks absent owner/ID, absence of artifact/key, reserves exact binding, checks both directions and absence again, generates and writes key only after marker, reads key back, verifies exact bound sentinel after independent close/reopen, then CAS marks verifiedClosed and rechecks both catalog directions.
- Error/ambiguous paths preserve all markers, keys and artifacts, with no retry, destructive repair, recovery reset or automatic rekey. Closed verification is not permission, a live DB handle, proof of encryption, or an offline lease.
- BoundClosedStoreBoundary must provide exclusive private filesystem ownership, actual verified cipher and sentinel on the same connection, no-create existing open, and close on all paths. The caller must own the complete exclusive catalog/vault/filesystem lifecycle across processes; instance busy guard is not cross-process ownership.

Four focused regression test declarations cover ordering/collision, ambiguous reservation, foreign sentinel and no-create existing verification. They use fabricated in-memory ports only and do not verify atomic SQL, native crypto or durability. NOT TESTED.

G-03 remains OPEN: actual encrypted persistent atomic catalog, versioned key references and cross-process ownership are absent. G-04–08 and SG-03–08 remain OPEN. No API, dependency, codegen, database schema, demo data, operational access, release, or runtime change. Next 063 synthetic synchronization integration can proceed under existing blocked dispatch policy; real 062 completion remains a separate prerequisite for operational activation. No further routine user testing request before feature development is complete.
