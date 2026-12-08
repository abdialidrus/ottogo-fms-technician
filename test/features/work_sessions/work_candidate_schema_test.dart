import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/features/work_sessions/data/work_candidate_database.dart';
import 'package:sqlite3/sqlite3.dart';

typedef Fields = Map<String, Object?>;

Fields scope({String? store, String epoch = 'epoch-a'}) => {
  'store_id': store ?? WorkCandidateDatabase.fixtureBinding.storeId.value,
  'organization_id': 'org-a', 'group_id': 'group-a', 'entitlement_epoch': epoch,
};
Fields root({String work = 'w1', String epoch = 'epoch-a'}) =>
    {...scope(epoch: epoch), 'work_id': work};
Fields rev(Fields root, [String id = 'r0']) => {...root, 'revision_id': id};

Future<void> insert(WorkCandidateDatabase db, String table, Fields fields) =>
    db.customStatement('INSERT INTO $table (${fields.keys.join(', ')}) VALUES '
      '(${List.filled(fields.length, '?').join(', ')})', fields.values.toList());

Future<void> setupRoot(WorkCandidateDatabase db, Fields key,
    {String kind = 'installation'}) async {
  final partition = Map<String, Object?>.of(key)..remove('work_id');
  await db.customStatement(
    'INSERT INTO work_workspace_partitions '
    '(store_id, organization_id, group_id, entitlement_epoch) '
    'VALUES (?, ?, ?, ?) ON CONFLICT DO NOTHING', partition.values.toList());
  await insert(db, 'work_roots', {...key, 'kind': kind});
}

Future<void> initial(WorkCandidateDatabase db, Fields key,
    {String kind = 'installation', Fields extra = const {}}) =>
    insert(db, 'work_revisions', {...key, 'kind': kind, 'ordinal': 0,
      'state': 'draft', 'recorded_at_us': 100, 'checklist_count': 0,
      'evidence_count': 0, 'logical_bytes': 512, ...extra});

Future<void> next(WorkCandidateDatabase db, Fields key,
    {String state = 'draft', String kind = 'installation', int ordinal = 1,
    String previous = 'r0', int previousOrdinal = 0, Fields extra = const {}}) =>
    insert(db, 'work_revisions', {...key, 'kind': kind, 'ordinal': ordinal,
      'state': state, 'recorded_at_us': 200, 'previous_revision_id': previous,
      'previous_ordinal': previousOrdinal, 'previous_state': 'draft',
      'checklist_count': 0, 'evidence_count': 0, 'logical_bytes': 512, ...extra});

Fields installation(Fields key) => {...key, 'kind': 'installation',
  'checklist_version': 'fixture-installation-v1', 'placement': '',
  'connections': '', 'installation_notes': '', 'external_documentation': ''};

Fields manual(Fields key, {String id = 'e1'}) => {...key,
  'evidence_id': id, 'introduced_revision_id': 'r0', 'introduced_ordinal': 0,
  'work_kind': 'installation', 'captured_at_us': 100, 'evidence_kind': 'manual',
  'coverage': 'unverified', 'manual_namespace': 'vehicleLabel',
  'manual_literal': ' fixture label '};

Fields meter(Fields key) => {...key, 'evidence_id': 'meter',
  'introduced_revision_id': 'r0', 'introduced_ordinal': 0,
  'work_kind': 'installation', 'captured_at_us': 100, 'evidence_kind': 'meter',
  'coverage': 'unverified', 'generation_id': 'g1', 'observed_from_us': 10,
  'observed_through_us': 20, 'vehicle_id': 'v1', 'meter_kind': 'hourmeter',
  'meter_value_kind': 'integer', 'meter_integer': 9007199254740993,
  'measured_at_us': 90};

Fields marker(Fields key) => {...key, 'reviewed_revision_id': 'r0',
  'reviewed_ordinal': 0, 'state': 'completedLocally', 'completed_at_us': 200,
  'policy_version': 'fixture-work-completion-v1', 'unverified_reviewed': 1};

Fields pointer(Fields key, {int ordinal = 0, String state = 'draft',
    String? completion}) => {...key, 'ordinal': ordinal, 'state': state,
      'completion_revision_id': completion};

void main() {
  late WorkCandidateDatabase db;
  final rejected = throwsA(isA<SqliteException>());
  setUp(() {
    db = WorkCandidateDatabase.syntheticMemory();
    addTearDown(db.close);
  });

  test('fixed fixture sentinel and foreign keys on fresh isolated memory', () async {
    final row = await db.customSelect('SELECT * FROM work_fixture_identity').getSingle();
    expect(row.read<String>('account_id'), 'synthetic-work-a');
    expect(row.read<String>('store_id'), WorkCandidateDatabase.fixtureBinding.storeId.value);
    expect((await db.customSelect('PRAGMA foreign_keys').getSingle())
      .read<int>('foreign_keys'), 1);
    await expectLater(insert(db, 'work_workspace_partitions',
      scope(store: '34343434343434343434343434343434')), rejected);
  });

  test('root requires exact workspace and rejects malformed IDs', () async {
    await setupRoot(db, root());
    await expectLater(insert(db, 'work_roots', {...root(epoch: 'other'),
      'kind': 'installation'}), rejected);
    await expectLater(insert(db, 'work_roots', {...root(work: 'x/y'),
      'kind': 'installation'}), rejected);
  });

  test('revision zero, kind binding and unique ordinal', () async {
    final r = root();
    await setupRoot(db, r);
    await expectLater(initial(db, rev(r), extra: {'state': 'completedLocally'}), rejected);
    await expectLater(initial(db, rev(r), kind: 'maintenance'), rejected);
    await initial(db, rev(r));
    await expectLater(initial(db, rev(r, 'other')), rejected);
  });

  test('exact predecessor and draft-only ancestry', () async {
    final r = root();
    await setupRoot(db, r);
    await initial(db, rev(r));
    await expectLater(next(db, rev(r, 'missing'), previous: 'other'), rejected);
    await expectLater(next(db, rev(r, 'bad'), ordinal: 2), rejected);
    await next(db, rev(r, 'done'), state: 'completedLocally');
    await expectLater(next(db, rev(r, 'after'), ordinal: 2,
      previous: 'done', previousOrdinal: 1), rejected);
  });

  test('payload variant exact null shape preserves incomplete raw text', () async {
    final r = root();
    await setupRoot(db, r);
    await initial(db, rev(r));
    await expectLater(insert(db, 'work_revision_payloads',
      {...installation(rev(r)), 'pending_volume': '1,'}), rejected);
    await expectLater(insert(db, 'work_revision_payloads',
      {...installation(rev(r)), 'placement': null}), rejected);
    await insert(db, 'work_revision_payloads',
      {...installation(rev(r)), 'placement': '  fixture\n\t'});
    expect((await db.customSelect('SELECT placement FROM work_revision_payloads')
      .getSingle()).read<String>('placement'), '  fixture\n\t');
    final c = root(work: 'cal');
    await setupRoot(db, c, kind: 'calibration');
    await initial(db, rev(c), kind: 'calibration');
    await insert(db, 'work_revision_payloads', {...rev(c), 'kind': 'calibration',
      'calibration_notes': '', 'pending_volume': '1,', 'pending_reading': '',
      'pending_capacity': ''});
  });

  test('checklist position key and installation constraint', () async {
    final r = root();
    await setupRoot(db, r);
    await initial(db, rev(r));
    final row = {...rev(r), 'kind': 'installation', 'checklist_key': 'identity',
      'position': 0, 'answer': 'recorded', 'reason': ''};
    await insert(db, 'work_revision_checklist', row);
    await expectLater(insert(db, 'work_revision_checklist',
      {...row, 'checklist_key': 'other'}), rejected);
    await expectLater(insert(db, 'work_revision_checklist',
      {...row, 'checklist_key': 'other', 'position': 1, 'answer': 'notApplicable'}), rejected);
  });

  test('manual evidence variant rejects hidden pinned fields and ID reuse', () async {
    final r = root();
    await setupRoot(db, r);
    await initial(db, rev(r));
    await expectLater(insert(db, 'work_evidence',
      {...manual(r), 'vehicle_id': 'v1'}), rejected);
    await expectLater(insert(db, 'work_evidence',
      {...manual(r), 'coverage': 'fixtureObserved'}), rejected);
    await insert(db, 'work_evidence', manual(r));
    await next(db, rev(r, 'r1'));
    await expectLater(insert(db, 'work_evidence', {...manual(r),
      'introduced_revision_id': 'r1', 'introduced_ordinal': 1}), rejected);
  });

  test('evidence introduction requires exact revision ordinal and kind', () async {
    final r = root();
    await setupRoot(db, r);
    await initial(db, rev(r));
    await expectLater(insert(db, 'work_evidence',
      {...manual(r), 'introduced_ordinal': 1}), rejected);
    await expectLater(insert(db, 'work_evidence',
      {...manual(r), 'introduced_revision_id': 'missing'}), rejected);
    final m = root(work: 'm');
    await setupRoot(db, m, kind: 'maintenance');
    await initial(db, rev(m), kind: 'maintenance');
    await expectLater(insert(db, 'work_evidence', {...manual(m),
      'work_kind': 'maintenance', 'manual_namespace': 'bastLabel'}), rejected);
  });

  test('meter tags and UTC observation bounds', () async {
    final r = root();
    await setupRoot(db, r);
    await initial(db, rev(r));
    await expectLater(insert(db, 'work_evidence',
      {...meter(r), 'meter_binary64': 12.5}), rejected);
    await expectLater(insert(db, 'work_evidence',
      {...meter(r), 'observed_through_us': 101}), rejected);
    await expectLater(insert(db, 'work_evidence',
      {...meter(r), 'meter_integer': null}), rejected);
    await insert(db, 'work_evidence', meter(r));
    expect((await db.customSelect('SELECT meter_integer FROM work_evidence').getSingle())
      .read<int>('meter_integer'), 9007199254740993);
    await insert(db, 'work_evidence', {...meter(r), 'evidence_id': 'fraction',
      'meter_value_kind': 'binary64', 'meter_integer': null, 'meter_binary64': 12.25});
  });

  test('completed pointer requires exact marker and reviewed predecessor', () async {
    final r = root();
    await setupRoot(db, r);
    await initial(db, rev(r));
    await next(db, rev(r, 'done'), state: 'completedLocally');
    final p = pointer(rev(r, 'done'), ordinal: 1, state: 'completedLocally',
      completion: 'done');
    await expectLater(insert(db, 'active_work_revisions', p), rejected);
    await expectLater(insert(db, 'work_completion_markers',
      {...marker(rev(r, 'done')), 'reviewed_revision_id': 'wrong'}), rejected);
    await expectLater(insert(db, 'work_completion_markers',
      {...marker(rev(r, 'done')), 'completed_at_us': 201}), rejected);
    await insert(db, 'work_completion_markers', marker(rev(r, 'done')));
    await insert(db, 'active_work_revisions', p);
    expect((await db.customSelect('SELECT state FROM active_work_revisions').getSingle())
      .read<String>('state'), 'completedLocally');
  });

  test('independent roots and exact pointer namespace', () async {
    for (final r in [root(), root(work: 'w2'), root(epoch: 'epoch-b')]) {
      await setupRoot(db, r);
      await initial(db, rev(r));
      await insert(db, 'active_work_revisions', pointer(rev(r)));
    }
    await expectLater(insert(db, 'active_work_revisions',
      pointer(rev(root(work: 'missing')))), rejected);
    expect(await db.customSelect('SELECT * FROM active_work_revisions').get(), hasLength(3));
  });

  test('failed completion transaction retains old draft pointer', () async {
    final r = root();
    await setupRoot(db, r);
    await initial(db, rev(r));
    await insert(db, 'active_work_revisions', pointer(rev(r)));
    await expectLater(db.transaction(() async {
      await next(db, rev(r, 'done'), state: 'completedLocally');
      await insert(db, 'work_completion_markers', marker(rev(r, 'done')));
      await db.customStatement("UPDATE active_work_revisions SET revision_id = 'done', "
        "ordinal = 1, state = 'completedLocally', completion_revision_id = 'done'");
      await insert(db, 'work_completion_markers', marker(rev(r, 'done')));
    }), rejected);
    expect((await db.customSelect('SELECT revision_id FROM active_work_revisions').getSingle())
      .read<String>('revision_id'), 'r0');
    expect(await db.customSelect('SELECT * FROM work_revisions').get(), hasLength(1));
    expect(await db.customSelect('SELECT * FROM work_completion_markers').get(), isEmpty);
  });
}
