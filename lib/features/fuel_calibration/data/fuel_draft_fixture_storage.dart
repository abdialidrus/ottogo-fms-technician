import 'package:drift/drift.dart';

import '../domain/fuel_candidate_draft.dart';
import '../domain/fuel_candidate_limits.dart';
import '../domain/fuel_candidate_snapshot.dart';
import 'fuel_candidate_database.dart';
import 'fuel_fixture_storage.dart';

/// Trusted relational fixture helper, never a second database owner.
abstract final class FuelDraftFixtureStorage {
  static const _target = FuelFixtureStorage.targetPredicate;
  static const _draft = '$_target AND draft_id = ? AND original_generation_id = ?';
  static const _revision = '$_draft AND revision_id = ?';
  static const _draftColumns = [
    ...FuelFixtureStorage.targetColumns, 'draft_id', 'original_generation_id',
  ];
  static const _revisionColumns = [..._draftColumns, 'revision_id'];
  static Never _invalid() => FuelFixtureStorage.invalid();

  static List<String> _key(FuelDraftHistory h) => [
    ...FuelFixtureStorage.targetKey(h.identity.target), h.identity.draftId,
    h.original.identity.generationId,
  ];
  static Map<String, Object?> _fields(List<String> columns, List<String> values) =>
      Map<String, Object?>.fromIterables(columns, values);

  static Future<List<QueryRow>> _rows(FuelCandidateDatabase db, String table,
    String predicate, List<String> key, int limit, void Function() guard,
    {String? order}) async {
    guard();
    final rows = await db.customSelect(
      'SELECT * FROM $table WHERE $predicate'
      '${order == null ? '' : ' ORDER BY $order'} LIMIT ?',
      variables: [...key.map(Variable<String>.new), Variable<int>(limit)]).get();
    guard();
    return rows;
  }

  static Future<Map<String, Object?>?> pointer(FuelCandidateDatabase db,
    FuelCandidateTarget target, void Function() guard) async {
    final key = FuelFixtureStorage.targetKey(target);
    final rows = await _rows(db, 'active_fuel_revisions', _target, key, 2, guard);
    if (rows.isEmpty) return null;
    if (rows.length != 1) _invalid();
    final row = rows.single.data;
    FuelFixtureStorage.requireKey(row, FuelFixtureStorage.targetColumns, key);
    for (final name in ['draft_id', 'original_generation_id', 'revision_id']) {
      FuelCandidateLimits.id(FuelFixtureStorage.requiredValue<String>(row, name));
    }
    return row;
  }

  static Future<void> _requireAbsent(FuelCandidateDatabase db,
    FuelCandidateTarget target, void Function() guard) async {
    for (final table in ['fuel_drafts', 'fuel_revisions', 'fuel_revision_used_ids',
      'fuel_revision_edits', 'active_fuel_revisions']) {
      if ((await _rows(db, table, _target, FuelFixtureStorage.targetKey(target),
          1, guard)).isNotEmpty) _invalid();
    }
  }

  static Map<String, Object?> _correction(String? id) => {
    'target_point_id': id, 'target_active': id == null ? null : 1,
  };

  static Map<String, Object?> _intent(FuelDraftRevision revision, int ordinal) {
    final step = revision.step;
    final change = step?.change;
    final edit = change is FuelUpsertEdit ? change.edit : null;
    return {
      'ordinal': ordinal,
      'previous_revision_id': step?.expected.revisionId,
      'previous_ordinal': ordinal == 0 ? null : ordinal - 1,
      'intent_kind': change == null ? 'initial' : edit != null ? 'upsert' : 'discard',
      'local_id': edit?.id.value ?? (change is FuelDiscardEdit ? change.id.value : null),
      ..._correction(edit?.targetPointId),
      if (edit != null) ...FuelFixtureStorage.measurementFields(edit.measurement)
      else ...{'mv_kind': null, 'mv_integer': null, 'mv_binary64': null, 'liters': null},
      'edit_count': revision.edits.length, 'used_count': revision.usedIds.length,
      'logical_bytes': revision.logicalBytes,
    };
  }

  static Map<String, Object?> _ledger(FuelUsedEditId entry) => {
    'local_id': entry.id.value, ..._correction(entry.targetPointId),
    'retired': entry.retired ? 1 : 0,
  };

  static Map<String, Object?> _edit(FuelLocalEdit entry) => {
    'local_id': entry.id.value, ..._correction(entry.targetPointId), 'retired': 0,
    ...FuelFixtureStorage.measurementFields(entry.measurement),
  };

  // SQL numeric affinity may return integer or real for REAL columns.
  // Validate exact conversion independently before semantic comparison.
  static void _compare(Map<String, Object?> expected, Map<String, Object?> actual) {
    for (final entry in expected.entries) {
      final value = actual[entry.key];
      if (!actual.containsKey(entry.key)) _invalid();
      if (entry.value is double) {
        if (value is! num ||
            FuelCandidateLimits.binary64(value) != entry.value) _invalid();
      } else if (entry.value is int) {
        if (value is! int || value != entry.value) _invalid();
      } else if (value != entry.value) {
        _invalid();
      }
    }
  }

  static Future<void> insertRoot(FuelCandidateDatabase db,
    FuelDraftHistory h, void Function() guard) =>
      FuelFixtureStorage.insert(db, 'fuel_drafts', {
        ..._fields(_draftColumns, _key(h)),
        'original_vehicle_active': 1, 'original_calibration_active': 1,
      }, guard);

  static Future<void> insertRevision(FuelCandidateDatabase db,
    FuelDraftHistory h, void Function() guard) async {
    final revision = h.current;
    final key = _fields(_revisionColumns, [..._key(h), revision.identity.revisionId]);
    await FuelFixtureStorage.insert(db, 'fuel_revisions', {
      ...key, ..._intent(revision, h.revisions.length - 1),
    }, guard);
    for (final entry in revision.usedIds.values) {
      await FuelFixtureStorage.insert(db, 'fuel_revision_used_ids',
        {...key, ..._ledger(entry)}, guard);
    }
    for (final entry in revision.edits.values) {
      await FuelFixtureStorage.insert(db, 'fuel_revision_edits',
        {...key, ..._edit(entry)}, guard);
    }
  }

  static FuelLocalChange _decodeChange(Map<String, Object?> row) {
    final local = FuelLocalEditId(FuelFixtureStorage.requiredValue<String>(row, 'local_id'));
    switch (FuelFixtureStorage.requiredValue<String>(row, 'intent_kind')) {
      case 'discard':
        return FuelDiscardEdit(local);
      case 'upsert':
        final target = FuelFixtureStorage.optional<String>(row, 'target_point_id');
        final measurement = FuelFixtureStorage.measurement(row);
        return FuelUpsertEdit(target == null
          ? FuelLocalEdit.append(id: local, measurement: measurement)
          : FuelLocalEdit.correction(id: local, targetPointId: target, measurement: measurement));
      default:
        _invalid();
    }
  }

  static Future<void> _verifyChildren(FuelCandidateDatabase db,
    FuelDraftHistory h, void Function() guard) async {
    final revision = h.current;
    final key = [..._key(h), revision.identity.revisionId];
    final ledger = await _rows(db, 'fuel_revision_used_ids', _revision, key,
      revision.usedIds.length + 1, guard);
    final edits = await _rows(db, 'fuel_revision_edits', _revision, key,
      revision.edits.length + 1, guard);
    if (ledger.length != revision.usedIds.length || edits.length != revision.edits.length) _invalid();
    final seenLedger = <FuelLocalEditId>{};
    for (final row in ledger) {
      FuelFixtureStorage.requireKey(row.data, _revisionColumns, key);
      final id = FuelLocalEditId(FuelFixtureStorage.requiredValue<String>(row.data, 'local_id'));
      final expected = revision.usedIds[id];
      if (expected == null || !seenLedger.add(id)) _invalid();
      _compare(_ledger(expected), row.data);
    }
    final seenEdits = <FuelLocalEditId>{};
    for (final row in edits) {
      FuelFixtureStorage.requireKey(row.data, _revisionColumns, key);
      final id = FuelLocalEditId(FuelFixtureStorage.requiredValue<String>(row.data, 'local_id'));
      final expected = revision.edits[id];
      if (expected == null || !seenEdits.add(id)) _invalid();
      _compare(_edit(expected), row.data);
      if (!expected.measurement.sameAs(FuelFixtureStorage.measurement(row.data))) _invalid();
    }
  }

  /// Reconstruct all retained revisions, not only the selected working copy.
  /// Candidate reconstruction intentionally precedes pointer switching.
  static Future<FuelDraftHistory> reconstruct(FuelCandidateDatabase db,
    FuelCandidateTarget target, void Function() guard) async {
    final targetKey = FuelFixtureStorage.targetKey(target);
    final root = (await _rows(db, 'fuel_drafts', _target, targetKey, 2, guard)).single.data;
    FuelFixtureStorage.requireKey(root, FuelFixtureStorage.targetColumns, targetKey);
    if (!FuelFixtureStorage.flag(root, 'original_vehicle_active') ||
        !FuelFixtureStorage.flag(root, 'original_calibration_active')) _invalid();
    final identity = FuelDraftIdentity(target: target,
      draftId: FuelFixtureStorage.requiredValue<String>(root, 'draft_id'));
    final originalId = FuelSnapshotIdentity(target: target,
      generationId: FuelFixtureStorage.requiredValue<String>(root, 'original_generation_id'));
    final original = await FuelFixtureStorage.reconstruct(db, originalId, guard);
    final key = [...targetKey, identity.draftId, originalId.generationId];
    final rows = await _rows(db, 'fuel_revisions', _draft, key,
      FuelCandidateLimits.maxRevisions + 1, guard, order: 'ordinal');
    if (rows.isEmpty || rows.length > FuelCandidateLimits.maxRevisions) _invalid();
    FuelDraftHistory? history;
    var totalEdits = 0, totalUsed = 0;
    for (var i = 0; i < rows.length; i++) {
      guard();
      final row = rows[i].data;
      FuelFixtureStorage.requireKey(row, _draftColumns, key);
      final revision = FuelRevisionIdentity(draft: identity,
        revisionId: FuelFixtureStorage.requiredValue<String>(row, 'revision_id'));
      final prior = history;
      history = prior == null
        ? FuelDraftHistory.start(identity: identity, original: original, initial: revision)
        : prior.apply(FuelRevisionStep(expected: prior.current.identity, next: revision,
          change: _decodeChange(row)));
      _compare(_intent(history.current, i), row);
      await _verifyChildren(db, history, guard);
      totalEdits += history.current.edits.length;
      totalUsed += history.current.usedIds.length;
    }
    // Detect extra scoped rows, including rows outside the reconstructed key.
    for (final entry in {
      'fuel_revisions': rows.length, 'fuel_revision_edits': totalEdits,
      'fuel_revision_used_ids': totalUsed,
    }.entries) {
      if (await FuelFixtureStorage.count(db, entry.key, _target, targetKey, guard)
          != entry.value) _invalid();
    }
    guard();
    return history!;
  }

  static Future<FuelDraftHistory?> readCurrent(FuelCandidateDatabase db,
    FuelCandidateTarget target, void Function() guard) async {
    final row = await pointer(db, target, guard);
    if (row == null) {
      await _requireAbsent(db, target, guard);
      return null;
    }
    final history = await reconstruct(db, target, guard);
    _compare(_fields(_revisionColumns, [..._key(history), history.current.identity.revisionId]), row);
    guard();
    return history;
  }

  static void requireEquivalent(FuelDraftHistory expected, FuelDraftHistory actual) {
    if (expected.identity != actual.identity || expected.logicalBytes != actual.logicalBytes ||
        expected.revisions.length != actual.revisions.length) _invalid();
    FuelFixtureStorage.requireEquivalent(expected.original, actual.original);
    for (var i = 0; i < expected.revisions.length; i++) {
      final a = expected.revisions[i], b = actual.revisions[i];
      if (a.identity != b.identity || a.originalIdentity != b.originalIdentity ||
          a.edits.length != b.edits.length || a.usedIds.length != b.usedIds.length) _invalid();
      _compare(_intent(a, i), _intent(b, i));
      for (final entry in a.edits.entries) {
        final other = b.edits[entry.key];
        if (other == null) _invalid();
        _compare(_edit(entry.value), _edit(other));
      }
      for (final entry in a.usedIds.entries) {
        final other = b.usedIds[entry.key];
        if (other == null) _invalid();
        _compare(_ledger(entry.value), _ledger(other));
      }
    }
  }

  static Future<void> switchPointer(FuelCandidateDatabase db, FuelDraftHistory next,
    FuelRevisionIdentity? previous, void Function() guard) async {
    final key = _key(next);
    final revision = next.current.identity;
    guard();
    if (previous == null) {
      await FuelFixtureStorage.insert(db, 'active_fuel_revisions',
        _fields(_revisionColumns, [...key, revision.revisionId]), guard);
    } else {
      if (previous.draft != next.identity) _invalid();
      await db.customStatement('UPDATE active_fuel_revisions SET revision_id = ? '
        'WHERE $_draft AND revision_id = ?', [revision.revisionId, ...key, previous.revisionId]);
      guard();
    }
    final row = await pointer(db, next.identity.target, guard);
    if (row == null) _invalid();
    _compare(_fields(_revisionColumns, [...key, revision.revisionId]), row);
    guard();
  }
}
