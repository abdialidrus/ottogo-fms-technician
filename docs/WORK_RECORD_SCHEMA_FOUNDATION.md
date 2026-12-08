# M10.7C — Work record isolated Drift schema

Checkpoint 058C; baseline c02684875279a6e9bd8b9f3d60eb0a776012027f. Authored, NOT TESTED. Nine-table isolated fixed-A memory schema; no actual generated source, file-backed encrypted storage, migration, operational composition, API or outbox. Read WORK_RECORD_CANDIDATE_CONTRACTS.md and WORK_RECORD_STORAGE_ARCHITECTURE.md.

| Table | Purpose |
| --- | --- |
| work_fixture_identity | Fixed development origin/account/store sentinel |
| work_workspace_partitions | Exact store/org/group/epoch |
| work_roots | Stable work ID and immutable-kind expectation |
| work_revisions | Per-work revision ID, ordinal, draft-only predecessor, local state, observed UTC micros, row count and logical byte declarations |
| work_revision_payloads | Exact tagged kind-specific fields; no generic JSON |
| work_revision_checklist | Installation-only exact key and bounded unique position |
| work_evidence | Typed variant and immutable evidence ID per work; introduced at exact draft revision/ordinal/kind/state; cumulative evidence reconstructed from introduction ordinal |
| work_completion_markers | One local completion per work; exact terminal revision, reviewed predecessor, timestamp, fixture policy and explicit review |
| active_work_revisions | Per-work pointer exact revision/ordinal/state; completed pointer requires matching marker |

Independent WorkCandidateDatabase follows existing candidate constructor and migration style: private executor, public syntheticMemory only, NativeDatabase.memory, FK setup, v1 create transaction and fixed sentinel, beforeOpen FK and identity checks; upgrades refused. Actual Drift generator, SQLite engine, DDL and runtime behavior are unverified. No cross-feature FK or external DB handle, no real data, no encryption claim for memory rehearsal.

DDL checks exact ASCII identifier length/shape, bounded byte length text (preserves whitespace and rejects NUL; full UTF-8/control checks at owner), UTC micros bounds, tagged integer vs binary64 meter, explicit null shape for payload and evidence variants, assignment shape and timestamps, GPS and nonvehicle coverage unverified, BAST only installation, initial draft vs predecessor, unique ordinal, no successor of terminal revision via fixed draft predecessor FK, exact pointer and completion-marker relations. Evidence is normalized at introduction instead of duplicating every revision; owner must reconstruct cumulative rows in canonical ID order, validate captured time against introducing revision and enforce counts/limits and exact prior payload retention. Completion duplicates kind payload/checklist snapshot, no new evidence. SQL row shape/FKs do not enforce full semantic completeness, historical immutability against direct UPDATE/DELETE, pointer monotonicity/CAS, chronological revision order, policy satisfaction, root/aggregate budgets or authoritative admission. E/F private owner must enforce these by exact reconstruction, transaction/readback, pointer-last, terminal checks and durable-review design; no SQL triggers or generic raw production access. A completed marker alone is not authoritative or a successful sync. SQL affinity may coerce values; actual runtime type/precision, control characters and semantic validation need evidence. No real retention or capacity guarantee.

Required and protected schema/generated pair in scripts/verify.py, shared native verifier inherits the protections. CLI temporary fake-FVM fixture updated with synthetic contents only in temp repos; two new regression methods for missing generated output before SDK and generator drift before format. Actual lib/features/work_sessions/data/work_candidate_database.g.dart deliberately absent until real local generator. No fake production generated source. 12 new Dart schema test declarations (sentinel/FK, scope, ordinal/kind/terminal ancestry, payload, checklist, evidence, tagged meter, marker/pointer, independent roots and rollback). 19 prior domain + 12 schema = 31 intended M10.7 declarations, 2 CLI. All NOT TESTED; not discovered/pass counts. No tests, analyzer, formatter, codegen, dependency resolution, build, CI, API or deployment executed.

Next M10.7D fabricated evidence capture boundary and typed requests; no cross-feature permission or real API. E/F storage owner and transactions, G projection/security, H acceptance review. WR-A01–08 and M10.2–M10.6/ESA/DOC gates remain OPEN.
