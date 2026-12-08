import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_candidate_snapshot.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/data/fuel_fixture_storage.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/data/fuel_draft_fixture_storage.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_candidate_draft.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_candidate_limits.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/data/fuel_candidate_database.dart';
import 'package:sqlite3/sqlite3.dart';

typedef Fields = Map<String, Object?>;

Fields scope({String? store, String epoch = 'epoch-a'}) => {
  'store_id': store ?? FuelCandidateDatabase.fixtureBinding.storeId.value,
  'organization_id': 'org-a', 'group_id': 'group-a', 'entitlement_epoch': epoch,
};
Fields target({String vehicle = 'v1', String calibration = 'c1', String epoch = 'epoch-a'}) =>
    {...scope(epoch: epoch), 'vehicle_id': vehicle, 'calibration_id': calibration};
Fields generation(Fields target, [String id = 's1']) => {...target, 'generation_id': id};
Fields draft(Fields target, {String id = 'd1', String original = 's1'}) =>
    {...target, 'draft_id': id, 'original_generation_id': original};
Fields revision(Fields draft, [String id = 'r0']) => {...draft, 'revision_id': id};
Fields measurement({String kind = 'integer', Object? integer = 9007199254740993,
  Object? binary64, Object? liters = 12.5}) => {
  'mv_kind': kind, 'mv_integer': integer, 'mv_binary64': binary64, 'liters': liters,
};
Fields correction(String id) => {'target_point_id': id, 'target_active': 1};

Future<void> insert(FuelCandidateDatabase db, String table, Fields fields) =>
    db.customStatement(
      'INSERT INTO $table (${fields.keys.join(', ')}) VALUES '
      '(${List.filled(fields.length, '?').join(', ')})', fields.values.toList());
Future<void> setupTarget(FuelCandidateDatabase db, Fields key) async {
  final partition = Map<String, Object?>.of(key)..remove('vehicle_id')..remove('calibration_id');
  await db.customStatement(
    'INSERT INTO fuel_workspace_partitions (store_id, organization_id, group_id, entitlement_epoch) '
    'VALUES (?, ?, ?, ?) ON CONFLICT DO NOTHING', partition.values.toList());
  await insert(db, 'fuel_targets', key);
}
Future<void> snapshot(FuelCandidateDatabase db, Fields key, {Fields extra = const {}}) =>
    insert(db, 'fuel_snapshots', {...key, 'coverage': 'unverified', 'point_count': 2,
      'vehicle_from_us': 1000001, 'vehicle_through_us': 1000002,
      'master_from_us': 1000003, 'master_through_us': 1000004,
      'points_from_us': 1000005, 'points_through_us': 1000006,
      'vehicle_active': 1, 'master_vehicle_active': 1, 'calibration_active': 1,
      'tank_capacity_l': 120.0, 'created_at_us': 1767225600123456,
      'plate_number': '', ...extra});
Future<void> point(FuelCandidateDatabase db, Fields key, {String id = 'p1',
  int active = 1, Fields? values}) =>
    insert(db, 'fuel_snapshot_points', {...key, 'point_id': id, 'active': active,
      'created_at_us': 1767225600123456, ...(values ?? measurement())});
Future<void> group(FuelCandidateDatabase db, Fields key, {String id = 'group-a', int position = 0}) =>
    insert(db, 'fuel_snapshot_groups', {...key, 'member_group_id': id, 'position': position});
Future<void> createDraft(FuelCandidateDatabase db, Fields key) =>
    insert(db, 'fuel_drafts', {...key, 'original_vehicle_active': 1,
      'original_calibration_active': 1});
Future<void> initial(FuelCandidateDatabase db, Fields key) =>
    insert(db, 'fuel_revisions', {...key, 'ordinal': 0, 'intent_kind': 'initial',
      'edit_count': 0, 'used_count': 0, 'logical_bytes': 130});
Future<void> change(FuelCandidateDatabase db, Fields key, {String previous = 'r0',
  int ordinal = 1, int previousOrdinal = 0, Fields extra = const {}}) =>
    insert(db, 'fuel_revisions', {...key, 'ordinal': ordinal,
      'previous_revision_id': previous, 'previous_ordinal': previousOrdinal,
      'intent_kind': 'upsert', 'local_id': 'l1', ...measurement(),
      'edit_count': 1, 'used_count': 1, 'logical_bytes': 500, ...extra});
Future<void> ledger(FuelCandidateDatabase db, Fields key, {String id = 'l1',
  int retired = 0, Fields extra = const {}}) =>
    insert(db, 'fuel_revision_used_ids', {...key, 'local_id': id,
      'retired': retired, ...extra});
Future<void> edit(FuelCandidateDatabase db, Fields key, {String id = 'l1', Fields extra = const {}}) =>
    insert(db, 'fuel_revision_edits', {...key, 'local_id': id, 'retired': 0,
      ...measurement(), ...extra});
FuelCandidateTarget fixtureTarget({String vehicle = 'v1'}) {
  final binding = FuelCandidateDatabase.fixtureBinding;
  return FuelCandidateTarget(partition: FuelCandidatePartition(binding: binding,
    workspace: WorkspaceIdentity(owner: binding.owner, organizationId: 'org-a',
      groupId: 'group-a', epoch: 'epoch-a')), vehicleId: vehicle, calibrationId: 'c1');
}

Future<FuelDraftHistory> validHistory(FuelCandidateDatabase db) async {
  final t = fixtureTarget();
  final key = generation(target());
  await setupTarget(db, target());
  await snapshot(db, key, extra: {'point_count': 1});
  await group(db, key);
  await point(db, key);
  await insert(db, 'active_fuel_snapshots', key);
  final original = await FuelFixtureStorage.reconstruct(db,
    FuelSnapshotIdentity(target: t, generationId: 's1'), () {});
  final identity = FuelDraftIdentity(target: t, draftId: 'd1');
  final start = FuelDraftHistory.start(identity: identity, original: original,
    initial: FuelRevisionIdentity(draft: identity, revisionId: 'r0'));
  await FuelDraftFixtureStorage.insertRoot(db, start, () {});
  await FuelDraftFixtureStorage.insertRevision(db, start, () {});
  await FuelDraftFixtureStorage.switchPointer(db, start, null, () {});
  final next = start.apply(FuelRevisionStep(expected: start.current.identity,
    next: FuelRevisionIdentity(draft: identity, revisionId: 'r1'),
    change: FuelUpsertEdit(FuelLocalEdit.correction(id: FuelLocalEditId('l1'),
      targetPointId: 'p1', measurement: FuelCandidateMeasurement(mv: 1250.25, liters: 15.5)))));
  await FuelDraftFixtureStorage.insertRevision(db, next, () {});
  await FuelDraftFixtureStorage.switchPointer(db, next, start.current.identity, () {});
  return next;
}

Matcher get rejected => throwsA(isA<SqliteException>());

void main() {
  late FuelCandidateDatabase db;
  setUp(() => db = FuelCandidateDatabase.syntheticMemory());
  tearDown(() => db.close());

  test('fixed fuel fixture binding schema and foreign key enforcement', () async {
    final row = await db.customSelect('SELECT * FROM fuel_fixture_identity').getSingle();
    expect(row.read<String>('store_id'), FuelCandidateDatabase.fixtureBinding.storeId.value);
    expect(row.read<String>('account_id'), 'synthetic-fuel-a');
    expect(row.read<String>('api_base'), 'https://fuel-fixture.example.invalid/api/');
    expect(row.read<int>('schema_version'), 1);
    expect((await db.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), 1);
    expect((await db.customSelect('PRAGMA foreign_keys').getSingle()).read<int>('foreign_keys'), 1);
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    await expectLater(insert(db, 'fuel_workspace_partitions', scope(store: 'f' * 32)), rejected);
  });

  test('snapshot exact target and manifest coverage interval constraints', () async {
    final key = generation(target());
    await expectLater(snapshot(db, key), rejected);
    await setupTarget(db, target());
    for (final extra in <Fields>[
      {'coverage': 'completeObserved'}, {'point_count': 10001},
      {'master_from_us': 1000001}, {'vehicle_active': 0}, {'tank_capacity_l': double.infinity},
    ]) {
      await expectLater(snapshot(db, key, extra: extra), rejected);
    }
    await expectLater(snapshot(db, generation(target(epoch: 'epoch-b'))), rejected);
    await expectLater(snapshot(db, generation(target(vehicle: 'v2'))), rejected);
    await snapshot(db, key);
    final row = await db.customSelect('SELECT * FROM fuel_snapshots').getSingle();
    expect(row.read<String>('coverage'), 'unverified');
    expect(row.data['vehicle_name'], isNull);
    expect(row.read<String>('plate_number'), '');
  });

  test('tagged mV retains integer precision and binary64 fractional values', () async {
    final key = generation(target());
    await setupTarget(db, target());
    await snapshot(db, key);
    await point(db, key);
    await point(db, key, id: 'p2', active: 0,
      values: measurement(kind: 'binary64', integer: null, binary64: 1250.25, liters: -1.25));
    final rows = await db.customSelect('SELECT * FROM fuel_snapshot_points ORDER BY point_id').get();
    expect(rows.first.data['mv_integer'], 9007199254740993);
    expect(rows.first.data['mv_binary64'], isNull);
    expect(rows.last.read<String>('mv_kind'), 'binary64');
    expect(rows.last.read<double>('mv_binary64'), 1250.25);
    expect(rows.last.read<double>('liters'), -1.25);
    expect(rows.last.read<int>('created_at_us'), 1767225600123456);
    expect(rows.last.read<int>('active'), 0);
  });

  test('invalid tags missing scalar and contradictory representations rejected', () async {
    final key = generation(target());
    await setupTarget(db, target());
    await snapshot(db, key);
    for (final values in [
      measurement(kind: 'other'), measurement(integer: null),
      measurement(binary64: 1.25), measurement(kind: 'binary64', integer: null),
      measurement(kind: 'binary64', integer: null, binary64: double.infinity),
      measurement(liters: null),
    ]) {
      await expectLater(point(db, key, values: values), rejected);
    }
    await expectLater(point(db, generation(target(), 'missing')), rejected);
    await point(db, key);
    await expectLater(point(db, key), rejected);
  });

  test('group positions and membership are unique within exact snapshot', () async {
    final key = generation(target());
    await setupTarget(db, target());
    await snapshot(db, key);
    await group(db, key);
    await expectLater(group(db, key, position: 1), rejected);
    await expectLater(group(db, key, id: 'other'), rejected);
    await expectLater(group(db, key, id: 'other', position: 128), rejected);
    await group(db, key, id: 'other', position: 1);
    await expectLater(db.customStatement('DELETE FROM fuel_snapshots'), rejected);
  });

  test('one draft per target references active original independent of latest pointer', () async {
    final t = target();
    final original = generation(t);
    final latest = generation(t, 's2');
    await setupTarget(db, t);
    await snapshot(db, original);
    await snapshot(db, latest, extra: {'calibration_active': 0});
    await expectLater(createDraft(db, draft(t, original: 's2')), rejected);
    await createDraft(db, draft(t));
    await expectLater(createDraft(db, draft(t, id: 'd2')), rejected);
    await insert(db, 'active_fuel_snapshots', original);
    await db.customStatement("UPDATE active_fuel_snapshots SET generation_id = 's2'");
    expect((await db.customSelect('SELECT original_generation_id FROM fuel_drafts').getSingle())
      .read<String>('original_generation_id'), 's1');
    await expectLater(db.customStatement("DELETE FROM fuel_snapshots WHERE generation_id = 's1'"), rejected);
    await expectLater(db.customStatement("UPDATE fuel_snapshots SET calibration_active = 0 WHERE generation_id = 's1'"), rejected);
  });

  test('revision predecessor ordinal is exact and initial cannot contain an intent', () async {
    final t = target(), d = draft(t);
    await setupTarget(db, t);
    await snapshot(db, generation(t));
    await createDraft(db, d);
    await expectLater(change(db, revision(d, 'r1')), rejected);
    await expectLater(insert(db, 'fuel_revisions', {...revision(d),
      'ordinal': 0, 'intent_kind': 'initial', 'local_id': 'l1',
      'edit_count': 0, 'used_count': 0, 'logical_bytes': 130}), rejected);
    await initial(db, revision(d));
    await expectLater(initial(db, revision(d, 'duplicate')), rejected);
    await expectLater(change(db, revision(d, 'r2'), ordinal: 2), rejected);
    await change(db, revision(d, 'r1'));
    await expectLater(change(db, revision(d, 'r2'), previous: 'r1',
      ordinal: 2, previousOrdinal: 0), rejected);
    await expectLater(change(db, revision(d, 'r256'), previous: 'r1',
      ordinal: 256, previousOrdinal: 255), rejected);
    await change(db, revision(d, 'r2'), previous: 'r1', ordinal: 2, previousOrdinal: 1);
    await expectLater(db.customStatement("DELETE FROM fuel_revisions WHERE revision_id = 'r0'"), rejected);
  });

  test('correction intent references original active point, not newer snapshot', () async {
    final t = target(), d = draft(t);
    final original = generation(t), latest = generation(t, 's2');
    await setupTarget(db, t);
    await snapshot(db, original);
    await snapshot(db, latest);
    await point(db, original);
    await point(db, original, id: 'inactive', active: 0);
    await point(db, latest, id: 'newer');
    await createDraft(db, d);
    await initial(db, revision(d));
    for (final id in ['inactive', 'newer', 'missing']) {
      await expectLater(change(db, revision(d, 'r1'), extra: correction(id)), rejected);
    }
    await expectLater(change(db, revision(d, 'r1'),
      extra: {'target_point_id': 'p1'}), rejected);
    await change(db, revision(d, 'r1'), extra: correction('p1'));
  });

  test('ledger required for live edits and retired entries cannot be live', () async {
    final t = target(), d = draft(t), key = revision(d, 'r1');
    await setupTarget(db, t);
    await snapshot(db, generation(t));
    await createDraft(db, d);
    await initial(db, revision(d));
    await change(db, key);
    await expectLater(edit(db, key), rejected);
    await ledger(db, key, retired: 1);
    await expectLater(edit(db, key), rejected);
    await ledger(db, key, id: 'l2');
    await edit(db, key, id: 'l2');
    await expectLater(db.customStatement("UPDATE fuel_revision_used_ids SET retired = 1 WHERE local_id = 'l2'"), rejected);
  });

  test('two live corrections for same original point rejected', () async {
    final t = target(), d = draft(t), key = revision(d, 'r1');
    await setupTarget(db, t);
    await snapshot(db, generation(t));
    await point(db, generation(t));
    await createDraft(db, d);
    await initial(db, revision(d));
    await change(db, key, extra: correction('p1'));
    for (final id in ['l1', 'l2']) {
      await ledger(db, key, id: id, extra: correction('p1'));
    }
    await edit(db, key, extra: correction('p1'));
    await expectLater(edit(db, key, id: 'l2', extra: correction('p1')), rejected);
  });

  test('independent target pointers and exact draft revision scope', () async {
    for (final t in [target(), target(vehicle: 'v2'), target(calibration: 'c2')]) {
      await setupTarget(db, t);
      await snapshot(db, generation(t));
      await insert(db, 'active_fuel_snapshots', generation(t));
      await createDraft(db, draft(t));
      await initial(db, revision(draft(t)));
      await insert(db, 'active_fuel_revisions', revision(draft(t)));
    }
    await expectLater(insert(db, 'active_fuel_revisions',
      revision(draft(target(epoch: 'epoch-b')))), rejected);
    await expectLater(insert(db, 'active_fuel_revisions', revision(draft(target()), 'missing')), rejected);
    expect(await db.customSelect('SELECT * FROM active_fuel_snapshots').get(), hasLength(3));
    expect(await db.customSelect('SELECT * FROM active_fuel_revisions').get(), hasLength(3));
  });

  test('failed revision transaction preserves prior revision and snapshot pointer', () async {
    final t = target(), d = draft(t), key = revision(d, 'r1');
    await setupTarget(db, t);
    await snapshot(db, generation(t));
    await insert(db, 'active_fuel_snapshots', generation(t));
    await createDraft(db, d);
    await initial(db, revision(d));
    await insert(db, 'active_fuel_revisions', revision(d));
    await expectLater(db.transaction(() async {
      await change(db, key);
      await ledger(db, key);
      await edit(db, key);
      await db.customStatement("UPDATE active_fuel_revisions SET revision_id = 'r1'");
      await edit(db, key);
    }), rejected);
    expect((await db.customSelect('SELECT revision_id FROM active_fuel_revisions').getSingle())
      .read<String>('revision_id'), 'r0');
    expect((await db.customSelect('SELECT generation_id FROM active_fuel_snapshots').getSingle())
      .read<String>('generation_id'), 's1');
    expect(await db.customSelect('SELECT * FROM fuel_revisions').get(), hasLength(1));
    expect(await db.customSelect('SELECT * FROM fuel_revision_edits').get(), isEmpty);
    expect(await db.customSelect('SELECT * FROM fuel_revision_used_ids').get(), isEmpty);
  });

  test('confirmed absence refuses dangling target while allowing shared workspace', () async {
    await setupTarget(db, target());
    await db.transaction(() async {
      await FuelFixtureStorage.requireBinding(db, fixtureTarget().partition, () {});
      await FuelFixtureStorage.requireAbsent(db, fixtureTarget(vehicle: 'v2'), () {});
      await expectLater(FuelFixtureStorage.requireAbsent(db, fixtureTarget(), () {}),
        throwsFormatException);
    });
  });

  test('reconstruction checks group ordinals and dedicated count before returning', () async {
    final key = generation(target());
    final id = FuelSnapshotIdentity(target: fixtureTarget(), generationId: 's1');
    await setupTarget(db, target());
    await snapshot(db, key);
    await expectLater(db.transaction(() => FuelFixtureStorage.reconstruct(db, id, () {})),
      throwsFormatException);
    await group(db, key, position: 1);
    await expectLater(db.transaction(() => FuelFixtureStorage.reconstruct(db, id, () {})),
      throwsFormatException);
    await db.customStatement('UPDATE fuel_snapshot_groups SET position = 0');
    await point(db, key);
    await expectLater(db.transaction(() => FuelFixtureStorage.reconstruct(db, id, () {})),
      throwsFormatException);
    await point(db, key, id: 'p2', values: measurement(kind: 'binary64', integer: null, binary64: 1.25));
    final result = await db.transaction(() => FuelFixtureStorage.reconstruct(db, id, () {}));
    expect(result.points['p1']!.measurement.mv, 9007199254740993);
    expect(result.points['p2']!.measurement.integerMv, isFalse);
    expect(result.manifest.completenessVerified, isFalse);
  });

  test('semantic readback catches same-size measurement substitution', () async {
    final key = generation(target());
    final id = FuelSnapshotIdentity(target: fixtureTarget(), generationId: 's1');
    await setupTarget(db, target());
    await snapshot(db, key, extra: {'point_count': 1});
    await group(db, key);
    await point(db, key);
    final first = await db.transaction(() => FuelFixtureStorage.reconstruct(db, id, () {}));
    await db.customStatement('UPDATE fuel_snapshot_points SET liters = 13.5');
    final second = await db.transaction(() => FuelFixtureStorage.reconstruct(db, id, () {}));
    expect(second.logicalBytes, first.logicalBytes);
    expect(() => FuelFixtureStorage.requireEquivalent(first, second), throwsFormatException);
  });

  test('draft replay verifies actual persisted measurement and ledger values', () async {
    final expected = await db.transaction(() => validHistory(db));
    final result = await db.transaction(() =>
      FuelDraftFixtureStorage.readCurrent(db, fixtureTarget(), () {}));
    final restored = result!;
    FuelDraftFixtureStorage.requireEquivalent(expected, restored);
    expect(restored.current.edits[FuelLocalEditId('l1')]!.measurement.liters, 15.5);
    expect(restored.current.edits[FuelLocalEditId('l1')]!.targetPointId, 'p1');
    await db.customStatement("UPDATE fuel_revision_edits SET liters = 16.5 WHERE revision_id = 'r1'");
    await expectLater(db.transaction(() =>
      FuelDraftFixtureStorage.readCurrent(db, fixtureTarget(), () {})), throwsFormatException);
  });

  test('draft reconstruction rejects valid FK but contradictory ledger target', () async {
    await db.transaction(() => validHistory(db));
    await db.customStatement("UPDATE fuel_revision_used_ids SET target_point_id = NULL, target_active = NULL WHERE revision_id = 'r1'");
    await expectLater(db.transaction(() =>
      FuelDraftFixtureStorage.readCurrent(db, fixtureTarget(), () {})), throwsFormatException);
  });

  test('missing or historical draft pointer cannot masquerade as current history', () async {
    await db.transaction(() => validHistory(db));
    await db.customStatement("UPDATE active_fuel_revisions SET revision_id = 'r0'");
    await expectLater(db.transaction(() =>
      FuelDraftFixtureStorage.readCurrent(db, fixtureTarget(), () {})), throwsFormatException);
    await db.customStatement('DELETE FROM active_fuel_revisions');
    await expectLater(db.transaction(() =>
      FuelDraftFixtureStorage.readCurrent(db, fixtureTarget(), () {})), throwsFormatException);
  });

  test('draft revision failure rolls back new intent and preserves committed measurements', () async {
    final expected = await db.transaction(() => validHistory(db));
    final next = expected.apply(FuelRevisionStep(expected: expected.current.identity,
      next: FuelRevisionIdentity(draft: expected.identity, revisionId: 'r2'),
      change: FuelDiscardEdit(FuelLocalEditId('l1'))));
    await expectLater(db.transaction(() async {
      await FuelDraftFixtureStorage.insertRevision(db, next, () {});
      await FuelDraftFixtureStorage.switchPointer(db, next, expected.current.identity, () {});
      throw StateError('fixture transaction failure');
    }), throwsStateError);
    final recovered = await db.transaction(() =>
      FuelDraftFixtureStorage.readCurrent(db, fixtureTarget(), () {}));
    final restored = recovered!;
    FuelDraftFixtureStorage.requireEquivalent(expected, restored);
    expect(restored.current.edits[FuelLocalEditId('l1')]!.measurement.liters, 15.5);
    expect(restored.current.usedIds[FuelLocalEditId('l1')]!.retired, isFalse);
  });
}
