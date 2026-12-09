import 'package:drift/drift.dart';

import '../domain/work_candidate_evidence.dart';
import '../domain/work_candidate_history.dart';
import '../domain/work_candidate_identity.dart';
import 'work_candidate_database.dart';
import 'work_fixture_codec.dart';

enum WorkFixtureCommitMatch { prior, candidate }

/// Trusted fixture helper only. The private owner must supply a
/// serialized transaction and admission guard. No public operational API.
abstract final class WorkDraftFixtureStorage {
  static const _scopeColumns = ['store_id', 'organization_id', 'group_id', 'entitlement_epoch'];
  static const _rootColumns = [..._scopeColumns, 'work_id'];
  static const _scope = 'store_id = ? AND organization_id = ? AND group_id = ? AND entitlement_epoch = ?';
  static const _root = '$_scope AND work_id = ?';
  static const _revision = '$_root AND revision_id = ?';
  static const _tables = ['work_roots', 'work_revisions', 'work_revision_payloads',
    'work_revision_checklist', 'work_evidence', 'work_completion_markers', 'active_work_revisions'];

  static Never _invalid() => WorkFixtureCodec.invalid();
  static List<String> _scopeKey(WorkCandidatePartition p) => [
    p.binding.storeId.value, p.workspace.organizationId, p.workspace.groupId, p.workspace.epoch,
  ];
  static List<String> _key(CandidateWorkId id) => [..._scopeKey(id.partition), id.value];
  static Map<String, Object?> _rootFields(CandidateWorkId id) =>
      Map<String, Object?>.fromIterables(_rootColumns, _key(id));

  static Future<List<QueryRow>> _rows(WorkCandidateDatabase db, String table,
      String predicate, List<String> key, int limit, void Function() guard,
      {String? order}) async {
    guard();
    final rows = await db.customSelect('SELECT * FROM $table WHERE $predicate'
      '${order == null ? '' : ' ORDER BY $order'} LIMIT ?',
      variables: [...key.map(Variable<String>.new), Variable<int>(limit)]).get();
    guard();
    return rows;
  }

  static Future<void> _insert(WorkCandidateDatabase db, String table,
      Map<String, Object?> row, void Function() guard) async {
    guard();
    await db.customStatement('INSERT INTO $table (${row.keys.join(', ')}) VALUES '
      '(${List.filled(row.length, '?').join(', ')})', row.values.toList());
    guard();
  }

  static Future<void> requireBinding(WorkCandidateDatabase db,
      WorkCandidatePartition partition, void Function() guard) async {
    guard();
    final b = WorkCandidateDatabase.fixtureBinding;
    if (partition.binding != b) _invalid();
    final fk = await db.customSelect('PRAGMA foreign_keys').getSingle();
    guard();
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    guard();
    final sentinel = await db.customSelect('SELECT * FROM work_fixture_identity LIMIT 2').get();
    guard();
    if (sentinel.length != 1) _invalid();
    WorkFixtureCodec.compare({'foreign_keys': 1}, fk.data);
    WorkFixtureCodec.compare({'user_version': db.schemaVersion}, version.data);
    WorkFixtureCodec.compare({'singleton': 1, 'store_id': b.storeId.value,
      'environment': b.owner.environment.name, 'api_base': b.owner.apiBase.toString(),
      'account_id': b.owner.accountId, 'schema_version': db.schemaVersion}, sentinel.single.data);
    final violations = await db.customSelect(
      'SELECT 1 AS violation FROM pragma_foreign_key_check LIMIT 1').get();
    guard();
    if (violations.isNotEmpty) _invalid();
  }

  /// The private fixture owner maintains an independent committed ledger.
  /// Compare store-wide counts and logical bytes without exposing any rows.
  static Future<void> requireInventory(WorkCandidateDatabase db,
      Map<CandidateWorkId, CandidateWorkHistory> expected, void Function() guard) async {
    final totals = <String, int>{
      'work_workspace_partitions': expected.isEmpty ? 0 : 1,
      'work_roots': expected.length,
      'active_work_revisions': expected.length,
      'work_revisions': 0, 'work_revision_payloads': 0,
      'work_revision_checklist': 0, 'work_evidence': 0,
      'work_completion_markers': 0,
    };
    var logicalBytes = 0;
    for (final h in expected.values) {
      guard();
      if (!identical(expected[h.identity], h)) _invalid();
      logicalBytes += h.logicalBytes;
      if (h.current.state == CandidateWorkState.completedLocally) {
        totals['work_completion_markers'] = totals['work_completion_markers']! + 1;
      }
      totals['work_revisions'] = totals['work_revisions']! + h.revisions.length;
      totals['work_revision_payloads'] = totals['work_revision_payloads']! + h.revisions.length;
      totals['work_evidence'] = totals['work_evidence']! + h.current.evidence.length;
      for (final r in h.revisions) {
        totals['work_revision_checklist'] = totals['work_revision_checklist']! +
            WorkFixtureCodec.checklist(r.payload).length;
      }
    }
    for (final entry in totals.entries) {
      guard();
      final row = await db.customSelect('SELECT COUNT(*) AS n FROM ${entry.key}').getSingle();
      guard();
      WorkFixtureCodec.compare({'n': entry.value}, row.data);
    }
    guard();
    final sum = await db.customSelect(
      'SELECT COALESCE(SUM(logical_bytes), 0) AS n FROM work_revisions').getSingle();
    guard();
    WorkFixtureCodec.compare({'n': logicalBytes}, sum.data);
  }

  /// Inspect a settled uncertain transaction under the same serialized owner.
  /// Read only: accept exactly one of the independent prior/candidate histories,
  /// then verify every other retained root and the complete store inventory.
  /// No fallback on a mismatching history with a matching revision ID.
  static Future<WorkFixtureCommitMatch> inspectCommit(
      WorkCandidateDatabase db, WorkCandidatePartition partition,
      Map<CandidateWorkId, CandidateWorkHistory> expected,
      CandidateWorkHistory candidate, void Function() guard) async {
    guard();
    final id = candidate.identity;
    final prior = expected[id];
    if (id.partition != partition ||
        candidate.current.predecessor != prior?.current.identity ||
        candidate.revisions.length != (prior?.revisions.length ?? 0) + 1 ||
        expected.length > WorkCandidateLimits.maxRoots ||
        expected.keys.any((key) => key.partition != partition)) _invalid();
    await requireBinding(db, partition, guard);
    Future<CandidateWorkHistory?> read(CandidateWorkId target) async {
      try {
        return await readCurrent(db, target, guard);
      } on ArgumentError {
        _invalid();
      }
    }

    final actual = await read(id);
    final WorkFixtureCommitMatch match;
    final Map<CandidateWorkId, CandidateWorkHistory> verified;
    if (actual != null && actual.current.identity == candidate.current.identity) {
      WorkFixtureCodec.requireEquivalent(candidate, actual);
      match = WorkFixtureCommitMatch.candidate;
      verified = {...expected, id: candidate};
    } else if (prior == null && actual == null) {
      match = WorkFixtureCommitMatch.prior;
      verified = expected;
    } else if (prior != null && actual != null &&
        actual.current.identity == prior.current.identity) {
      WorkFixtureCodec.requireEquivalent(prior, actual);
      match = WorkFixtureCommitMatch.prior;
      verified = expected;
    } else {
      _invalid();
    }
    await requireInventory(db, verified, guard);
    for (final entry in verified.entries) {
      guard();
      if (entry.key == id) continue;
      final other = await read(entry.key);
      if (other == null) _invalid();
      WorkFixtureCodec.requireEquivalent(entry.value, other);
    }
    guard();
    return match;
  }

  static Future<void> requireAbsent(WorkCandidateDatabase db, CandidateWorkId id,
      void Function() guard) async {
    for (final table in _tables) {
      if ((await _rows(db, table, _root, _key(id), 1, guard)).isNotEmpty) _invalid();
    }
  }

  static Future<void> insertRoot(WorkCandidateDatabase db, CandidateWorkHistory h,
      void Function() guard) async {
    if (h.revisions.length != 1 || h.current.evidence.isNotEmpty ||
        h.current.state != CandidateWorkState.draft) _invalid();
    await requireAbsent(db, h.identity, guard);
    guard();
    await db.customStatement('INSERT INTO work_workspace_partitions '
      '(store_id, organization_id, group_id, entitlement_epoch) VALUES (?, ?, ?, ?) '
      'ON CONFLICT DO NOTHING', _scopeKey(h.identity.partition));
    guard();
    await _insert(db, 'work_roots', {..._rootFields(h.identity),
      'kind': h.current.payload.kind.name}, guard);
  }

  /// Persist the next revision and newly introduced draft evidence only.
  /// For a terminal revision also insert its exact completion marker.
  static Future<void> insertRevision(WorkCandidateDatabase db, CandidateWorkHistory h,
      void Function() guard) async {
    final r = h.current;
    if (r.state == CandidateWorkState.completedLocally && r.ordinal == 0) _invalid();
    final root = _rootFields(h.identity);
    final key = {...root, 'revision_id': r.identity.value};
    await _insert(db, 'work_revisions', {...root, ...WorkFixtureCodec.revision(r)}, guard);
    await _insert(db, 'work_revision_payloads', {...key, ...WorkFixtureCodec.payload(r.payload)}, guard);
    final entries = WorkFixtureCodec.checklist(r.payload);
    for (var i = 0; i < entries.length; i++) {
      await _insert(db, 'work_revision_checklist',
        {...key, ...WorkFixtureCodec.checklistRow(entries[i], i)}, guard);
    }
    final previous = r.ordinal == 0 ? null : h.revisions[r.ordinal - 1];
    for (final entry in r.evidence.entries) {
      if (previous?.evidence.containsKey(entry.key) ?? false) continue;
      if (r.state != CandidateWorkState.draft) _invalid();
      await _insert(db, 'work_evidence', {...root,
        'introduced_revision_id': r.identity.value, 'introduced_ordinal': r.ordinal,
        'introduced_state': 'draft', 'work_kind': r.payload.kind.name,
        ...WorkFixtureCodec.evidence(entry.value)}, guard);
    }
    if (r.state == CandidateWorkState.completedLocally) {
      await _insert(db, 'work_completion_markers',
        {...root, ...WorkFixtureCodec.completion(r)}, guard);
    }
  }

  static Future<int> _count(WorkCandidateDatabase db, String table,
      CandidateWorkId id, void Function() guard) async {
    guard();
    final row = await db.customSelect('SELECT COUNT(*) AS n FROM $table WHERE $_root',
      variables: _key(id).map(Variable<String>.new).toList()).getSingle();
    guard();
    return WorkFixtureCodec.requiredValue<int>(row.data, 'n');
  }

  /// Rebuild every retained revision including an exact terminal marker.
  /// Candidate reconstruction precedes pointer switching.
  static Future<CandidateWorkHistory> reconstruct(WorkCandidateDatabase db,
      CandidateWorkId id, void Function() guard) async {
    try {
      return await _reconstruct(db, id, guard);
    } on ArgumentError {
      // Stored values are untrusted input. Normalize invalid domain fields
      // to the same redacted integrity failure as structural row mismatches.
      _invalid();
    }
  }

  static Future<CandidateWorkHistory> _reconstruct(WorkCandidateDatabase db,
      CandidateWorkId id, void Function() guard) async {
    final key = _key(id), root = _rootFields(id);
    final roots = await _rows(db, 'work_roots', _root, key, 2, guard);
    if (roots.length != 1) _invalid();
    WorkFixtureCodec.compare(root, roots.single.data);
    final revisions = await _rows(db, 'work_revisions', _root, key,
      WorkCandidateLimits.maxRevisions + 1, guard, order: 'ordinal');
    if (revisions.isEmpty || revisions.length > WorkCandidateLimits.maxRevisions) _invalid();
    final evidenceRows = await _rows(db, 'work_evidence', _root, key,
      WorkCandidateLimits.maxEvidence + 1, guard, order: 'introduced_ordinal, evidence_id');
    if (evidenceRows.length > WorkCandidateLimits.maxEvidence) _invalid();
    final markers = await _rows(db, 'work_completion_markers', _root, key, 2, guard);
    if (markers.length > 1) _invalid();
    var evidenceIndex = 0, checklistTotal = 0;
    var terminalSeen = false;
    CandidateWorkHistory? history;
    for (var i = 0; i < revisions.length; i++) {
      guard();
      final row = revisions[i].data;
      WorkFixtureCodec.compare({...root, 'ordinal': i}, row);
      final state = WorkFixtureCodec.enumValue(CandidateWorkState.values,
        WorkFixtureCodec.requiredValue<String>(row, 'state'));
      final terminal = state == CandidateWorkState.completedLocally;
      if (terminalSeen || (terminal && (i == 0 || i != revisions.length - 1))) _invalid();
      final rid = CandidateWorkRevisionId(work: id,
        value: WorkFixtureCodec.requiredValue<String>(row, 'revision_id'));
      final rkey = [...key, rid.value];
      final fields = {...root, 'revision_id': rid.value};
      final payloads = await _rows(db, 'work_revision_payloads', _revision, rkey, 2, guard);
      if (payloads.length != 1) _invalid();
      WorkFixtureCodec.compare(fields, payloads.single.data);
      final checklist = await _rows(db, 'work_revision_checklist', _revision, rkey,
        WorkCandidateLimits.maxChecklist + 1, guard, order: 'position');
      for (final c in checklist) {
        WorkFixtureCodec.compare(fields, c.data);
      }
      checklistTotal += checklist.length;
      final payload = WorkFixtureCodec.decodePayload(payloads.single.data,
        checklist.map((r) => r.data).toList());
      WorkFixtureCodec.compare({'kind': payload.kind.name}, roots.single.data);
      final at = WorkFixtureCodec.time(row, 'recorded_at_us');
      final additions = <WorkEvidence>[];
      while (evidenceIndex < evidenceRows.length) {
        final e = evidenceRows[evidenceIndex].data;
        final ordinal = WorkFixtureCodec.requiredValue<int>(e, 'introduced_ordinal');
        if (ordinal < i) _invalid();
        if (ordinal > i) break;
        WorkFixtureCodec.compare({...root, 'introduced_revision_id': rid.value,
          'introduced_ordinal': i, 'introduced_state': 'draft',
          'work_kind': payload.kind.name}, e);
        final decoded = WorkFixtureCodec.decodeEvidence(id.partition, e);
        if (decoded.capturedAt.isAfter(at) ||
            (history != null && decoded.capturedAt.isBefore(history.current.recordedAt))) _invalid();
        additions.add(decoded);
        evidenceIndex++;
      }
      // Create port cannot introduce evidence at ordinal zero.
      if (i == 0 && additions.isNotEmpty) _invalid();
      final prior = history;
      if (terminal) {
        if (prior == null || additions.isNotEmpty || markers.length != 1) _invalid();
        final marker = markers.single.data;
        // Replay the fixed policy, not a caller-supplied policy or a trusted marker bit.
        WorkFixtureCodec.requirePayloadEquivalent(prior.current.payload, payload);
        try {
          history = prior.apply(CompleteCandidateWork(expected: prior.current.identity,
            next: rid, recordedAt: at, policy: const SyntheticWorkCompletionPolicy(),
            unverifiedEvidenceReviewed: true));
        } on ArgumentError {
          _invalid();
        }
        WorkFixtureCodec.compare({...root, ...WorkFixtureCodec.completion(history.current)}, marker);
        terminalSeen = true;
      } else {
        history = prior == null
            ? CandidateWorkHistory.start(initial: rid, recordedAt: at, payload: payload, evidence: additions)
            : prior.apply(SaveCandidateWork(expected: prior.current.identity, next: rid,
              recordedAt: at, payload: payload, appendEvidence: additions));
        // Capture cannot simultaneously edit text.
        if (prior != null && additions.isNotEmpty) {
          WorkFixtureCodec.requirePayloadEquivalent(prior.current.payload, payload);
        }
      }
      WorkFixtureCodec.compare(WorkFixtureCodec.revision(history.current), row);
    }
    if (evidenceIndex != evidenceRows.length || markers.length != (terminalSeen ? 1 : 0)) _invalid();
    for (final e in {'work_revisions': revisions.length,
      'work_revision_payloads': revisions.length, 'work_revision_checklist': checklistTotal,
      'work_evidence': evidenceRows.length, 'work_completion_markers': markers.length}.entries) {
      if (await _count(db, e.key, id, guard) != e.value) _invalid();
    }
    guard();
    return history!;
  }

  static Map<String, Object?> _pointer(CandidateWorkHistory h) => {
    ..._rootFields(h.identity), 'revision_id': h.current.identity.value,
    'ordinal': h.current.ordinal, 'state': h.current.state.name,
    'completion_revision_id': h.current.completion == null ? null : h.current.identity.value,
  };

  static Future<CandidateWorkHistory?> readCurrent(WorkCandidateDatabase db,
      CandidateWorkId id, void Function() guard) async {
    final rows = await _rows(db, 'active_work_revisions', _root, _key(id), 2, guard);
    if (rows.isEmpty) {
      await requireAbsent(db, id, guard);
      return null;
    }
    if (rows.length != 1) _invalid();
    final h = await reconstruct(db, id, guard);
    WorkFixtureCodec.compare(_pointer(h), rows.single.data);
    guard();
    return h;
  }

  /// Compare exact prior identity/ordinal/state, publish pointer last, and
  /// check affected row count. Caller must have reconstructed prior state.
  static Future<void> switchPointer(WorkCandidateDatabase db,
      CandidateWorkHistory next, CandidateWorkRevisionId? expected,
      void Function() guard) async {
    final r = next.current;
    if (r.predecessor != expected) _invalid();
    if (expected == null) {
      if (r.ordinal != 0 || r.state != CandidateWorkState.draft) _invalid();
      await _insert(db, 'active_work_revisions', _pointer(next), guard);
    } else {
      guard();
      final terminal = r.completion != null;
      final changed = await db.customUpdate('UPDATE active_work_revisions SET revision_id = ?, '
        'ordinal = ?, state = ?, completion_revision_id = ${terminal ? '?' : 'NULL'} '
        'WHERE $_root AND revision_id = ? AND ordinal = ? '
        "AND state = 'draft' AND completion_revision_id IS NULL",
        variables: [Variable<String>(r.identity.value), Variable<int>(r.ordinal),
          Variable<String>(r.state.name),
          if (terminal) Variable<String>(r.identity.value),
          ..._key(next.identity).map(Variable<String>.new), Variable<String>(expected.value),
          Variable<int>(r.ordinal - 1)]);
      guard();
      if (changed != 1) _invalid();
    }
    final rows = await _rows(db, 'active_work_revisions', _root, _key(next.identity), 2, guard);
    if (rows.length != 1) _invalid();
    WorkFixtureCodec.compare(_pointer(next), rows.single.data);
    guard();
  }
}
