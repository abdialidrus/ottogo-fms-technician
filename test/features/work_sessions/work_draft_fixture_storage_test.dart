import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/features/work_sessions/data/work_candidate_database.dart';
import 'package:ottogo_fms_technician/features/work_sessions/data/work_draft_fixture_storage.dart';
import 'package:ottogo_fms_technician/features/work_sessions/data/work_fixture_codec.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_evidence.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_history.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_identity.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_payload.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_capture_requests.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_capture_source.dart';

final anchor = DateTime.utc(2026, 1, 1, 0, 0, 0, 0, 123);
WorkCandidatePartition partition({String epoch = 'epoch-a'}) {
  final b = WorkCandidateDatabase.fixtureBinding;
  return WorkCandidatePartition(binding: b, workspace: WorkspaceIdentity(
    owner: b.owner, organizationId: 'org-a', groupId: 'group-a', epoch: epoch));
}
CandidateWorkHistory start({String work = 'w1', String epoch = 'epoch-a',
    CandidateWorkPayload? payload}) => CandidateWorkHistory.start(
  initial: CandidateWorkRevisionId(work: CandidateWorkId(partition: partition(epoch: epoch),
    value: work), value: 'r0'), recordedAt: anchor,
  payload: payload ?? InstallationWorkPayload(checklistVersion: 'fixture-installation-v1',
    checklist: [WorkChecklistEntry(key: 'identity', answer: WorkChecklistAnswer.incomplete)],
    placement: '  fixture\n\t'), evidence: []);
CandidateWorkHistory save(CandidateWorkHistory h, String next,
    {CandidateWorkPayload? payload, Iterable<WorkEvidence> evidence = const []}) =>
    h.apply(SaveCandidateWork(expected: h.current.identity,
      next: CandidateWorkRevisionId(work: h.identity, value: next),
      recordedAt: anchor, payload: payload ?? h.current.payload, appendEvidence: evidence));
List<WorkEvidence> catalog(CandidateWorkHistory h) {
  final items = [for (final s in WorkFixtureSelection.values)
    CapturePinnedWorkEvidence(evidenceId: s.name, selection: s)];
  final command = CaptureCandidateWorkEvidence(expected: h.current.identity,
    next: CandidateWorkRevisionId(work: h.identity, value: 'r1'), items: items);
  return [for (final item in items) WorkFixtureCatalog.evidence(
    WorkCaptureObservationRequest(command: command, item: item, observedAt: anchor)),
    ManualWorkEvidence(partition: h.identity.partition, evidenceId: 'manual',
      capturedAt: anchor, namespace: WorkManualNamespace.vehicleLabel, literal: '  fixture\n')];
}

void main() {
  late WorkCandidateDatabase db;
  void guard() {}
  Future<void> publish(CandidateWorkHistory next, [CandidateWorkHistory? prior]) =>
      db.transaction(() async {
        await WorkDraftFixtureStorage.requireBinding(db, next.identity.partition, guard);
        final actual = await WorkDraftFixtureStorage.readCurrent(db, next.identity, guard);
        if (prior == null) {
          expect(actual, isNull);
          await WorkDraftFixtureStorage.insertRoot(db, next, guard);
        } else {
          WorkFixtureCodec.requireEquivalent(prior, actual!);
        }
        await WorkDraftFixtureStorage.insertRevision(db, next, guard);
        final candidate = await WorkDraftFixtureStorage.reconstruct(db, next.identity, guard);
        WorkFixtureCodec.requireEquivalent(next, candidate);
        await WorkDraftFixtureStorage.switchPointer(db, next, prior?.current.identity, guard);
      });

  setUp(() {
    db = WorkCandidateDatabase.syntheticMemory();
    addTearDown(db.close);
  });

  CandidateWorkHistory complete(CandidateWorkHistory h) =>
      h.apply(CompleteCandidateWork(expected: h.current.identity,
        next: CandidateWorkRevisionId(work: h.identity, value: 'done'),
        recordedAt: anchor, policy: const SyntheticWorkCompletionPolicy(),
        unverifiedEvidenceReviewed: true));

  Future<CandidateWorkHistory> ready() async {
    final h = start(payload: InstallationWorkPayload(
      checklistVersion: SyntheticWorkCompletionPolicy.checklistVersion,
      checklist: [for (final key in SyntheticWorkCompletionPolicy.requiredChecklist)
        WorkChecklistEntry(key: key, answer: WorkChecklistAnswer.recorded)],
      placement: 'fixture placement', connections: 'fixture connections', notes: 'fixture notes'));
    await publish(h);
    final draft = save(h, 'r1', evidence: catalog(h));
    await publish(draft, h);
    return draft;
  }

  test('persisted invalid domain text is a redacted integrity failure', () async {
    final h = start();
    await publish(h);
    // SQL byte bounds allow this C1 control; the lossless domain text
    // contract does not. This tests reconstruction, not a raw SQL guarantee.
    await db.customStatement('UPDATE work_revision_payloads SET placement = ?',
      [String.fromCharCode(0x85)]);
    await expectLater(WorkDraftFixtureStorage.readCurrent(db, h.identity, guard),
      throwsA(isA<FormatException>().having((e) => e.message, 'message',
        'Invalid work fixture storage.')));
  });

  test('terminal round trip preserves all payloads evidence and exact marker', () async {
    final prior = await ready();
    final terminal = complete(prior);
    await publish(terminal, prior);
    final rebuilt = (await WorkDraftFixtureStorage.readCurrent(db, prior.identity, guard))!;
    WorkFixtureCodec.requireEquivalent(terminal, rebuilt);
    expect(rebuilt.current.completion?.reviewedDraft, prior.current.identity);
    expect(rebuilt.current.completion?.completedAt, anchor);
    expect(rebuilt.current.completion?.policyVersion, SyntheticWorkCompletionPolicy.version);
    expect(rebuilt.current.evidence.length, prior.current.evidence.length);
    expect(await db.customSelect('SELECT * FROM work_completion_markers').get(), hasLength(1));
    expect(await db.customSelect('SELECT * FROM work_evidence').get(), hasLength(prior.current.evidence.length));
  });

  test('terminal payload tampering is rejected even if byte count stays equal', () async {
    final prior = await ready();
    await publish(complete(prior), prior);
    await db.customStatement("UPDATE work_revision_payloads SET placement = 'fixture Placement' "
      "WHERE revision_id = 'done'");
    await expectLater(WorkDraftFixtureStorage.readCurrent(db, prior.identity, guard),
      throwsFormatException);
  });

  test('marker and terminal snapshot roll back together before pointer publication', () async {
    final prior = await ready();
    final terminal = complete(prior);
    await expectLater(db.transaction(() async {
      await WorkDraftFixtureStorage.insertRevision(db, terminal, guard);
      expect(await db.customSelect('SELECT * FROM work_completion_markers').get(), hasLength(1));
      throw StateError('fixture before pointer');
    }), throwsStateError);
    expect(await db.customSelect('SELECT * FROM work_completion_markers').get(), isEmpty);
    WorkFixtureCodec.requireEquivalent(prior,
      (await WorkDraftFixtureStorage.readCurrent(db, prior.identity, guard))!);
  });

  test('missing terminal marker before pointer publication is rejected', () async {
    final prior = await ready();
    final terminal = complete(prior);
    await expectLater(db.transaction(() async {
      await WorkDraftFixtureStorage.insertRevision(db, terminal, guard);
      await db.customStatement('DELETE FROM work_completion_markers');
      await WorkDraftFixtureStorage.reconstruct(db, prior.identity, guard);
    }), throwsFormatException);
    WorkFixtureCodec.requireEquivalent(prior,
      (await WorkDraftFixtureStorage.readCurrent(db, prior.identity, guard))!);
  });

  test('terminal with structurally valid but unqualified prior fails policy replay', () async {
    final prior = await ready();
    final terminal = complete(prior);
    await publish(terminal, prior);
    // Change all snapshots consistently; policy replay must still reject.
    await db.customStatement("UPDATE work_revision_checklist SET answer = 'incomplete' "
      "WHERE checklist_key = 'identity'");
    await expectLater(WorkDraftFixtureStorage.readCurrent(db, prior.identity, guard),
      throwsFormatException);
  });

  test('stale draft pointer cannot hide a terminal record', () async {
    final prior = await ready();
    await publish(complete(prior), prior);
    await db.customStatement("UPDATE active_work_revisions SET revision_id = 'r1', "
      "ordinal = 1, state = 'draft', completion_revision_id = NULL");
    await expectLater(WorkDraftFixtureStorage.readCurrent(db, prior.identity, guard),
      throwsFormatException);
  });

  test('completed pointer CAS cannot be used as an editable predecessor', () async {
    final prior = await ready();
    final terminal = complete(prior);
    await publish(terminal, prior);
    final alternative = save(prior, 'alternative');
    await expectLater(db.transaction(() async {
      // SQL allows another draft branch only if ordinal is unused; here it is not.
      // Even without a new candidate row, exact CAS must reject the terminal pointer.
      await WorkDraftFixtureStorage.switchPointer(db, alternative, prior.current.identity, guard);
    }), throwsFormatException);
    WorkFixtureCodec.requireEquivalent(terminal,
      (await WorkDraftFixtureStorage.readCurrent(db, prior.identity, guard))!);
  });

  test('inspection rejects candidate identity with different semantic content', () async {
    final h = start();
    await publish(h);
    final expected = save(h, 'r1');
    final altered = save(h, 'r1', payload: InstallationWorkPayload(
      checklistVersion: 'v2', checklist: [], placement: 'fixture altered'));
    await publish(altered, h);
    await expectLater(db.transaction(() => WorkDraftFixtureStorage.inspectCommit(
      db, h.identity.partition, {h.identity: h}, expected, guard)), throwsFormatException);
    WorkFixtureCodec.requireEquivalent(altered,
      (await WorkDraftFixtureStorage.readCurrent(db, h.identity, guard))!);
  });

  test('inspection verifies every other root, not only aggregate counts', () async {
    final h = start(), other = start(work: 'other');
    await publish(h);
    await publish(other);
    final candidate = save(h, 'r1');
    await publish(candidate, h);
    await db.customStatement("UPDATE work_revision_payloads SET placement = '  fixturE\n\t' "
      "WHERE work_id = 'other'");
    await expectLater(db.transaction(() => WorkDraftFixtureStorage.inspectCommit(
      db, h.identity.partition, {h.identity: h, other.identity: other}, candidate, guard)),
      throwsFormatException);
  });

  test('inspection rejects dangling candidate records instead of inferring absence', () async {
    final candidate = start();
    await WorkDraftFixtureStorage.insertRoot(db, candidate, guard);
    await expectLater(db.transaction(() => WorkDraftFixtureStorage.inspectCommit(
      db, candidate.identity.partition, {}, candidate, guard)), throwsFormatException);
  });

  test('inspection rejects a different persisted revision and performs no repair', () async {
    final h = start();
    await publish(h);
    final candidate = save(h, 'r1'), third = save(h, 'unexpected');
    await publish(third, h);
    await expectLater(db.transaction(() => WorkDraftFixtureStorage.inspectCommit(
      db, h.identity.partition, {h.identity: h}, candidate, guard)), throwsFormatException);
    WorkFixtureCodec.requireEquivalent(third,
      (await WorkDraftFixtureStorage.readCurrent(db, h.identity, guard))!);
  });

  test('all kind payloads round trip without normalization', () async {
    final payloads = <CandidateWorkPayload>[
      InstallationWorkPayload(checklistVersion: 'v1', checklist: [
        WorkChecklistEntry(key: 'b', answer: WorkChecklistAnswer.notApplicable, reason: 'fixture'),
        WorkChecklistEntry(key: 'a', answer: WorkChecklistAnswer.recorded)],
        placement: '  fixture\n'),
      MaintenanceWorkPayload(condition: '  condition\t'),
      CalibrationWorkPayload(pendingVolume: '1,', pendingReading: ' ', pendingCapacity: '-'),
    ];
    for (var i = 0; i < payloads.length; i++) {
      final h = start(work: 'w$i', payload: payloads[i]);
      await publish(h);
      WorkFixtureCodec.requireEquivalent(h,
        (await WorkDraftFixtureStorage.readCurrent(db, h.identity, guard))!);
    }
  });

  test('all evidence variants and tagged integer survive normalized storage', () async {
    final h = start();
    await publish(h);
    final next = save(h, 'r1', evidence: catalog(h));
    await publish(next, h);
    final later = save(next, 'r2');
    await publish(later, next);
    final rebuilt = (await WorkDraftFixtureStorage.readCurrent(db, h.identity, guard))!;
    WorkFixtureCodec.requireEquivalent(later, rebuilt);
    expect(rebuilt.revisions.first.evidence, isEmpty);
    final meter = rebuilt.current.evidence['odometer']! as MeterWorkEvidence;
    expect(meter.value, isA<int>());
    expect(meter.value, 9007199254740993);
    expect(await db.customSelect('SELECT * FROM work_evidence').get(), hasLength(13));
  });

  test('scope isolation permits identical work ID across fixture epochs', () async {
    final a = start(), b = start(epoch: 'epoch-b');
    await publish(a);
    await publish(b);
    WorkFixtureCodec.requireEquivalent(a,
      (await WorkDraftFixtureStorage.readCurrent(db, a.identity, guard))!);
    WorkFixtureCodec.requireEquivalent(b,
      (await WorkDraftFixtureStorage.readCurrent(db, b.identity, guard))!);
  });

  test('dangling root is not absence', () async {
    final h = start();
    await WorkDraftFixtureStorage.insertRoot(db, h, guard);
    await expectLater(WorkDraftFixtureStorage.readCurrent(db, h.identity, guard),
      throwsFormatException);
  });

  test('missing child payload and wrong declared bytes fail reconstruction', () async {
    final h = start();
    await publish(h);
    await db.customStatement('UPDATE work_revisions SET logical_bytes = logical_bytes + 1');
    await expectLater(WorkDraftFixtureStorage.reconstruct(db, h.identity, guard), throwsFormatException);
    await db.customStatement('UPDATE work_revisions SET logical_bytes = logical_bytes - 1');
    await db.customStatement('DELETE FROM work_revision_payloads');
    await expectLater(WorkDraftFixtureStorage.reconstruct(db, h.identity, guard), throwsFormatException);
  });

  test('checklist position gaps fail semantic replay', () async {
    final h = start();
    await publish(h);
    await db.customStatement('UPDATE work_revision_checklist SET position = 2');
    await expectLater(WorkDraftFixtureStorage.reconstruct(db, h.identity, guard), throwsFormatException);
  });

  test('candidate cannot combine text changes and evidence capture', () async {
    final h = start();
    await publish(h);
    final next = save(h, 'r1', payload: InstallationWorkPayload(checklistVersion: 'v2',
      checklist: []), evidence: catalog(h));
    await expectLater(db.transaction(() async {
      await WorkDraftFixtureStorage.insertRevision(db, next, guard);
      await WorkDraftFixtureStorage.reconstruct(db, h.identity, guard);
    }), throwsFormatException);
    WorkFixtureCodec.requireEquivalent(h,
      (await WorkDraftFixtureStorage.readCurrent(db, h.identity, guard))!);
  });

  test('stale pointer CAS rolls back candidate and evidence', () async {
    final h = start();
    await publish(h);
    final next = save(h, 'r1', evidence: catalog(h));
    await publish(next, h);
    final later = save(next, 'r2');
    await expectLater(db.transaction(() async {
      await WorkDraftFixtureStorage.insertRevision(db, later, guard);
      // Simulate pointer discrepancy inside transaction.
      await db.customStatement("UPDATE active_work_revisions SET revision_id = 'r0', ordinal = 0");
      await WorkDraftFixtureStorage.switchPointer(db, later, next.current.identity, guard);
    }), throwsFormatException);
    WorkFixtureCodec.requireEquivalent(next,
      (await WorkDraftFixtureStorage.readCurrent(db, h.identity, guard))!);
  });

  test('valid but altered prior text is detected by full-history equivalence', () async {
    final h = start();
    await publish(h);
    await db.customStatement("UPDATE work_revision_payloads SET placement = '  fixturE\n\t'");
    final changed = await WorkDraftFixtureStorage.readCurrent(db, h.identity, guard);
    expect(() => WorkFixtureCodec.requireEquivalent(h, changed!), throwsFormatException);
  });

  test('failed guard after inserts rolls back all root and revision rows', () async {
    final h = start();
    await expectLater(db.transaction(() async {
      await WorkDraftFixtureStorage.insertRoot(db, h, guard);
      await WorkDraftFixtureStorage.insertRevision(db, h, guard);
      throw StateError('fixture guard');
    }), throwsStateError);
    expect(await WorkDraftFixtureStorage.readCurrent(db, h.identity, guard), isNull);
  });
}
