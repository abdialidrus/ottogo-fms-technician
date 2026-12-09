import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_models.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_evidence.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_history.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_identity.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_payload.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_ports.dart';

final anchor = DateTime.utc(2026, 1, 1);

WorkCandidatePartition partition({String org = 'org-a', String group = 'group-a',
  String epoch = 'epoch-a', AccountStoreBinding? binding}) {
  final b = binding ?? WorkCandidatePartition.fixtureBinding;
  return WorkCandidatePartition(binding: b, workspace: WorkspaceIdentity(
    owner: b.owner, organizationId: org, groupId: group, epoch: epoch));
}

CandidateWorkRevisionId rev(String id, {String work = 'w1', WorkCandidatePartition? scope}) =>
    CandidateWorkRevisionId(work: CandidateWorkId(partition: scope ?? partition(),
      value: work), value: id);

ManualWorkEvidence manual(String id, WorkManualNamespace namespace,
    {WorkCandidatePartition? scope, DateTime? at}) => ManualWorkEvidence(
  partition: scope ?? partition(), evidenceId: id, capturedAt: at ?? anchor,
  namespace: namespace, literal: '  fixture label  ');

WorkObservationWindow window() => WorkObservationWindow(from: anchor, through: anchor);

MeterWorkEvidence meter({num value = 12, DateTime? measuredAt}) => MeterWorkEvidence(
  partition: partition(), evidenceId: 'meter', capturedAt: anchor,
  generationId: 'g1', window: window(), vehicle: WorkFixtureVehicleId('v1'),
  meter: WorkMeterKind.hourmeter, value: value, measuredAt: measuredAt ?? anchor);

InstallationWorkPayload installation({Iterable<WorkChecklistEntry>? entries,
    String version = SyntheticWorkCompletionPolicy.checklistVersion}) =>
  InstallationWorkPayload(checklistVersion: version, checklist: entries ??
    SyntheticWorkCompletionPolicy.requiredChecklist.map((key) =>
      WorkChecklistEntry(key: key, answer: WorkChecklistAnswer.recorded)),
    placement: 'fixture location', connections: 'fixture notes', notes: 'fixture work');

CandidateWorkHistory start({CandidateWorkPayload? payload,
    Iterable<WorkEvidence>? evidence}) => CandidateWorkHistory.start(
  initial: rev('r0'), recordedAt: anchor, payload: payload ?? installation(),
  evidence: evidence ?? [
    manual('v', WorkManualNamespace.vehicleLabel),
    manual('g', WorkManualNamespace.gpsLabel),
  ]);

SaveCandidateWork save(CandidateWorkHistory h, String next, {
    CandidateWorkPayload? payload, Iterable<WorkEvidence> append = const [],
    DateTime? at}) => SaveCandidateWork(expected: h.current.identity,
      next: CandidateWorkRevisionId(work: h.identity, value: next),
      recordedAt: at ?? anchor, payload: payload ?? h.current.payload,
      appendEvidence: append);

CompleteCandidateWork complete(CandidateWorkHistory h, {bool reviewed = true}) =>
    CompleteCandidateWork(expected: h.current.identity,
      next: CandidateWorkRevisionId(work: h.identity, value: 'done'),
      recordedAt: anchor, policy: const SyntheticWorkCompletionPolicy(),
      unverifiedEvidenceReviewed: reviewed);

void main() {
  test('identity binds exact work partition and case-sensitive revision', () {
    expect(rev('r0'), rev('r0'));
    expect(rev('r0').hashCode, rev('r0').hashCode);
    for (final other in [rev('R0'), rev('r0', work: 'w2'),
      rev('r0', scope: partition(org: 'org-b')),
      rev('r0', scope: partition(group: 'group-b')),
      rev('r0', scope: partition(epoch: 'epoch-b'))]) {
      expect(rev('r0'), isNot(other));
    }
    expect(rev('r0').toString(), 'CandidateWorkRevisionId(redacted)');
  });

  test('fixture rejects foreign origin and wrong store binding', () {
    final b = WorkCandidatePartition.fixtureBinding;
    final foreign = AccountStoreIdentity(environment: StorageEnvironment.development,
      apiBase: Uri.parse('https://fuel-fixture.example.invalid/api/'),
      accountId: b.owner.accountId);
    expect(() => partition(binding: AccountStoreBinding(owner: foreign,
      storeId: b.storeId)), throwsArgumentError);
    expect(() => partition(binding: AccountStoreBinding(owner: b.owner,
      storeId: StoreId('a' * 32))), throwsArgumentError);
  });

  test('identifier and UTF8 limits preserve raw incomplete text', () {
    for (final invalid in ['', '..', 'a/b', 'a\n', 'x' * 129]) {
      expect(() => rev(invalid), throwsArgumentError);
    }
    const raw = '  1,\n\t';
    expect(CalibrationWorkPayload(pendingVolume: raw).pendingVolume, raw);
    expect(WorkCandidateLimits.text('é' * 2048), 'é' * 2048);
    for (final invalid in ['é' * 2049, '\u0000', '\u0085',
      String.fromCharCode(0xd800)]) {
      expect(() => WorkCandidateLimits.text(invalid), throwsArgumentError);
    }
  });

  test('manual identifiers remain literal and unverified', () {
    final item = manual('v', WorkManualNamespace.vehicleLabel);
    expect(item.literal, '  fixture label  ');
    expect(item.coverage, WorkEvidenceCoverage.unverified);
    expect(item.toString(), 'WorkEvidence(redacted)');
  });

  test('observation times must be UTC ordered and not after capture', () {
    expect(() => WorkObservationWindow(from: anchor,
      through: anchor.subtract(const Duration(seconds: 1))), throwsArgumentError);
    expect(() => WorkObservationWindow(from: DateTime(2026), through: anchor),
      throwsArgumentError);
    expect(() => meter(measuredAt: anchor.add(const Duration(seconds: 1))),
      throwsArgumentError);
  });

  test('meter observation rejects invalid values and retains integer tag', () {
    for (final bad in [double.nan, double.infinity, -1]) {
      expect(() => meter(value: bad), throwsArgumentError);
    }
    const large = 9007199254740993;
    expect(meter(value: large).value, large);
    expect(meter(value: large).value, isA<int>());
    expect(meter(value: 1.25).value, 1.25);
  });

  test('checklist immutable, canonical and bounded', () {
    final entries = [
      WorkChecklistEntry(key: 'z', answer: WorkChecklistAnswer.incomplete),
      WorkChecklistEntry(key: 'a', answer: WorkChecklistAnswer.recorded),
    ];
    final p = installation(entries: entries);
    entries.clear();
    expect(p.checklist.map((e) => e.key), ['a', 'z']);
    expect(() => p.checklist.clear(), throwsUnsupportedError);
    expect(() => installation(entries: [p.checklist.first, p.checklist.first]),
      throwsArgumentError);
    expect(() => installation(entries: List.generate(33, (i) =>
      WorkChecklistEntry(key: 'k$i', answer: WorkChecklistAnswer.recorded))),
      throwsArgumentError);
    expect(() => WorkChecklistEntry(key: 'x', answer: WorkChecklistAnswer.notApplicable),
      throwsArgumentError);
  });

  test('initial revision zero is not an absence or server acknowledgement', () {
    final h = start();
    expect(h.current.ordinal, 0);
    expect(h.current.predecessor, isNull);
    expect(h.current.state, CandidateWorkState.draft);
    final request = CreateCandidateWork(initial: h.current.identity,
      recordedAt: anchor, payload: h.current.payload);
    expect(request.initial, h.current.identity);
  });

  test('scope, duplicate and future evidence rejected before history construction', () {
    expect(() => start(evidence: [manual('a', WorkManualNamespace.vehicleLabel,
      scope: partition(epoch: 'other'))]), throwsArgumentError);
    expect(() => start(evidence: [manual('a', WorkManualNamespace.vehicleLabel),
      manual('a', WorkManualNamespace.gpsLabel)]), throwsArgumentError);
    expect(() => start(evidence: [manual('a', WorkManualNamespace.vehicleLabel,
      at: anchor.add(const Duration(seconds: 1)))]), throwsArgumentError);
    expect(() => start(evidence: List.generate(33, (i) =>
      manual('e$i', WorkManualNamespace.vehicleLabel))), throwsArgumentError);
  });

  test('BAST evidence is optional and installation-only', () {
    final b = manual('b', WorkManualNamespace.bastLabel);
    expect(start(evidence: [b]).current.evidence['b'], same(b));
    expect(() => start(payload: MaintenanceWorkPayload(), evidence: [b]),
      throwsArgumentError);
    expect(() => start(payload: CalibrationWorkPayload(), evidence: [b]),
      throwsArgumentError);
  });

  test('save pins prior evidence and rejects retarget or kind change', () {
    final h = start();
    final e = manual('new', WorkManualNamespace.gpsLabel);
    final changed = h.apply(save(h, 'r1', append: [e]));
    expect(changed.current.evidence['v'], same(h.current.evidence['v']));
    expect(changed.current.evidence['new'], same(e));
    expect(h.current.evidence.containsKey('new'), isFalse);
    expect(() => changed.current.evidence.clear(), throwsUnsupportedError);
    expect(() => changed.apply(save(changed, 'r2', append: [e])), throwsArgumentError);
    expect(() => changed.apply(save(changed, 'r2', payload: CalibrationWorkPayload())),
      throwsArgumentError);
  });

  test('stale cross-work reused and rollback revisions are rejected', () {
    final h = start();
    final first = save(h, 'r1');
    final next = h.apply(first);
    expect(() => next.apply(first), throwsArgumentError);
    expect(() => next.apply(save(next, 'r0')), throwsArgumentError);
    expect(() => SaveCandidateWork(expected: next.current.identity,
      next: rev('r2', work: 'other'), recordedAt: anchor,
      payload: installation(), appendEvidence: []), throwsArgumentError);
    expect(() => next.apply(save(next, 'r2', at: anchor.subtract(
      const Duration(seconds: 1)))), throwsArgumentError);
  });

  test('new evidence cannot predate prior revision but older retained evidence stays pinned', () {
    final h = start();
    final later = anchor.add(const Duration(seconds: 1));
    final prior = h.apply(save(h, 'r1', at: later));
    final tooEarly = manual('new', WorkManualNamespace.vehicleLabel, at: anchor);
    expect(() => prior.apply(save(prior, 'r2', at: later, append: [tooEarly])),
      throwsArgumentError);
    final atBoundary = manual('new', WorkManualNamespace.vehicleLabel, at: later);
    final next = prior.apply(save(prior, 'r2', at: later, append: [atBoundary]));
    expect(next.current.evidence['new'], same(atBoundary));
    expect(next.current.evidence['v'], same(h.current.evidence['v']));
    expect(prior.current.evidence.containsKey('new'), isFalse);
  });

  test('history replay preserves ordinal predecessor and raw fields', () {
    final p = CalibrationWorkPayload(pendingVolume: '1,');
    final h = start(payload: p, evidence: [meter()]);
    final step = save(h, 'r1', payload: CalibrationWorkPayload(notes: 'captured'));
    final replay = CandidateWorkHistory.replay(initial: h.current.identity,
      recordedAt: anchor, payload: p, evidence: [meter()], changes: [step]);
    expect(replay.current.ordinal, 1);
    expect(replay.current.predecessor, h.current.identity);
    expect((replay.revisions.first.payload as CalibrationWorkPayload).pendingVolume, '1,');
    expect(() => replay.revisions.clear(), throwsUnsupportedError);
  });

  test('completion needs explicit evidence review and preserves immutable draft', () {
    final h = start();
    expect(() => h.apply(complete(h, reviewed: false)), throwsArgumentError);
    final done = h.apply(complete(h));
    expect(done.current.state, CandidateWorkState.completedLocally);
    expect(done.current.completion?.reviewedDraft, h.current.identity);
    expect(done.current.completion?.policyVersion, SyntheticWorkCompletionPolicy.version);
    expect(done.current.payload, same(h.current.payload));
    expect(h.current.state, CandidateWorkState.draft);
    expect(() => done.apply(save(done, 'r2')), throwsArgumentError);
    expect(() => done.apply(complete(done)), throwsArgumentError);
  });

  test('missing checklist or incomplete maintenance cannot complete', () {
    for (final p in [installation(entries: []), installation(version: 'other'),
      MaintenanceWorkPayload()]) {
      final h = start(payload: p);
      expect(() => h.apply(complete(h)), throwsArgumentError);
    }
  });

  test('calibration requires typed observation and no unresolved raw input', () {
    final pending = start(payload: CalibrationWorkPayload(notes: 'capture',
      pendingReading: ' '), evidence: [meter()]);
    expect(() => pending.apply(complete(pending)), throwsArgumentError);
    final noObservation = start(payload: CalibrationWorkPayload(notes: 'capture'));
    expect(() => noObservation.apply(complete(noObservation)), throwsArgumentError);
    final h = start(payload: CalibrationWorkPayload(notes: 'capture'), evidence: [meter()]);
    expect(h.apply(complete(h)).current.state, CandidateWorkState.completedLocally);
  });

  test('GPS coverage always unverified and assignment replacement checks distinct IDs', () {
    final gps = GpsWorkEvidence(partition: partition(), evidenceId: 'gps',
      capturedAt: anchor, generationId: 'g', window: window(),
      gps: WorkFixtureGpsId('d'));
    expect(gps.coverage, WorkEvidenceCoverage.unverified);
    expect(() => AssignmentWorkEvidence(partition: partition(), evidenceId: 'a',
      capturedAt: anchor, generationId: 'v', window: window(),
      vehicle: WorkFixtureVehicleId('v'), gpsGenerationId: 'g',
      gpsWindow: window(), note: WorkAssignmentNote.replacement,
      expectedGps: gps.gps, proposedGps: gps.gps), throwsArgumentError);
  });

  test('revision count cap retains the last acknowledged candidate', () {
    var h = start();
    for (var i = 1; i < WorkCandidateLimits.maxRevisions; i++) {
      h = h.apply(save(h, 'r$i'));
    }
    expect(h.revisions.length, WorkCandidateLimits.maxRevisions);
    expect(() => h.apply(save(h, 'overflow')), throwsArgumentError);
    expect(h.current.ordinal, WorkCandidateLimits.maxRevisions - 1);
  });

  test('logical history budget rejects before replacing previous history', () {
    final raw = 'x' * WorkCandidateLimits.maxTextBytes;
    final p = installation(entries: List.generate(32, (i) =>
      WorkChecklistEntry(key: 'k$i', answer: WorkChecklistAnswer.recorded, reason: raw)));
    var h = start(payload: p);
    var rejected = false;
    for (var i = 1; i < WorkCandidateLimits.maxRevisions; i++) {
      try {
        h = h.apply(save(h, 'r$i'));
      } on ArgumentError {
        rejected = true;
        break;
      }
    }
    expect(rejected, isTrue);
    expect(h.logicalBytes, lessThanOrEqualTo(WorkCandidateLimits.maxHistoryBytes));
    expect(h.revisions.length, lessThan(WorkCandidateLimits.maxRevisions));
  });
}
