import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/workspace_admission.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/synthetic_work_capture.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_evidence.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_history.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_identity.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_payload.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_capture_requests.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_capture_source.dart';

final anchor = DateTime.utc(2026, 1, 1);
WorkCandidatePartition partition({String epoch = 'epoch-a'}) {
  final binding = WorkCandidatePartition.fixtureBinding;
  return WorkCandidatePartition(binding: binding, workspace: WorkspaceIdentity(
    owner: binding.owner, organizationId: 'org-a', groupId: 'group-a', epoch: epoch));
}
CandidateWorkHistory draft({WorkCandidatePartition? scope,
    CandidateWorkPayload? payload, Iterable<WorkEvidence> evidence = const []}) =>
    CandidateWorkHistory.start(initial: CandidateWorkRevisionId(
      work: CandidateWorkId(partition: scope ?? partition(), value: 'work-a'), value: 'r0'),
      recordedAt: anchor, payload: payload ?? InstallationWorkPayload(
        checklistVersion: 'fixture-installation-v1', checklist: []), evidence: evidence);

CapturePinnedWorkEvidence pinned(WorkFixtureSelection selection, [String id = 'e1']) =>
    CapturePinnedWorkEvidence(evidenceId: id, selection: selection);
CaptureManualWorkEvidence manual([String id = 'm1']) => CaptureManualWorkEvidence(
  evidenceId: id, namespace: WorkManualNamespace.vehicleLabel, literal: '  label\n');
CaptureCandidateWorkEvidence command(CandidateWorkHistory h,
    Iterable<WorkCaptureItem> items, {String next = 'r1'}) =>
    CaptureCandidateWorkEvidence(expected: h.current.identity,
      next: CandidateWorkRevisionId(work: h.identity, value: next), items: items);

final class Source implements SyntheticWorkObservationSource {
  Source(this.respond);
  final Future<Result<WorkCaptureObservationResponse>> Function(
    WorkCaptureObservationRequest, WorkCaptureCancellation) respond;
  int calls = 0;
  WorkCaptureCancellation? signal;
  @override
  Future<Result<WorkCaptureObservationResponse>> observe(
      WorkCaptureObservationRequest request, WorkCaptureCancellation cancellation) {
    calls++;
    signal = cancellation;
    return respond(request, cancellation);
  }
}

final class Harness {
  Harness({SyntheticWorkObservationSource? source, CandidateWorkHistory? history}) {
    current = history ?? draft();
    ticket = admission.activate(current.identity.partition.workspace);
    capture = SyntheticWorkCapture(partition: current.identity.partition,
      admission: admission, ticket: ticket,
      source: source ?? const FixedSyntheticWorkObservationSource(),
      clock: () => now(), isCurrent: (value) => identical(value, current));
  }
  final admission = WorkspaceAdmission();
  late final WorkspaceTicket ticket;
  late final SyntheticWorkCapture capture;
  late CandidateWorkHistory current;
  DateTime Function() now = () => anchor;
  Future<Result<StagedWorkCapture>> stage(Iterable<WorkCaptureItem> items) =>
      capture.stage(ticket, current, command(current, items));
}

Failure failure(Result<StagedWorkCapture> result) =>
    (result as Err<StagedWorkCapture>).failure;
StagedWorkCapture success(Result<StagedWorkCapture> result) =>
    (result as Ok<StagedWorkCapture>).value;

void main() {
  test('capture request bounded immutable unique and exact revision', () {
    final h = draft();
    final items = [manual()];
    final request = command(h, items);
    items.clear();
    expect(request.items, hasLength(1));
    expect(() => request.items.clear(), throwsUnsupportedError);
    expect(() => command(h, []), throwsArgumentError);
    expect(() => command(h, [manual(), manual()]), throwsArgumentError);
    expect(() => command(h, List.generate(33, (i) => manual('m$i'))),
      throwsArgumentError);
    expect(() => command(h, [manual()], next: 'r0'), throwsArgumentError);
  });

  test('manual capture preserves literal and bypasses observation source', () async {
    final source = Source((_, _) async => throw StateError('must not call'));
    final h = Harness(source: source);
    final staged = success(await h.stage([manual()]));
    final item = staged.candidate.current.evidence['m1']! as ManualWorkEvidence;
    expect(item.literal, '  label\n');
    expect(item.coverage, WorkEvidenceCoverage.unverified);
    expect(source.calls, 0);
    expect(h.current.current.evidence, isEmpty);
    expect(staged.change.payload, same(h.current.current.payload));
    expect(staged.candidate.current.predecessor, h.current.current.identity);
  });

  test('all closed catalog selections stage independently with exact tags', () async {
    final h = Harness();
    final staged = success(await h.stage([
      for (final selection in WorkFixtureSelection.values) pinned(selection, selection.name),
    ]));
    final rows = staged.candidate.current.evidence;
    expect(rows, hasLength(WorkFixtureSelection.values.length));
    expect((rows['gpsA']! as GpsWorkEvidence).coverage, WorkEvidenceCoverage.unverified);
    expect((rows['attach']! as AssignmentWorkEvidence).expectedGps, isNull);
    final replacement = rows['replacement']! as AssignmentWorkEvidence;
    expect(replacement.expectedGps?.value, 'fixture-gps-a');
    expect(replacement.proposedGps?.value, 'fixture-gps-b');
    expect((rows['hourmeter']! as MeterWorkEvidence).value, isA<double>());
    final odometer = rows['odometer']! as MeterWorkEvidence;
    expect(odometer.value, isA<int>());
    expect(odometer.value, 9007199254740993);
    expect((rows['fuelDraft']! as FuelDraftWorkEvidence).revisionId, 'fixture-fuel-revision-a');
    expect((rows['bast']! as BastWorkEvidence).bastId, 'fixture-bast-a');
    expect(staged.candidate.current.state, CandidateWorkState.draft);
  });

  test('mixed batch retains original and appends canonically', () async {
    final h = Harness();
    final first = success(await h.stage([manual()]));
    h.current = first.candidate;
    final second = success(await h.capture.stage(h.ticket, h.current,
      command(h.current, [pinned(WorkFixtureSelection.vehicleB, 'z'),
        pinned(WorkFixtureSelection.gpsA, 'a')], next: 'r2')));
    expect(second.candidate.current.evidence.keys, ['a', 'm1', 'z']);
    expect(second.candidate.current.evidence['m1'], same(first.candidate.current.evidence['m1']));
    expect(first.candidate.current.evidence, hasLength(1));
  });

  test('wrong ticket even same workspace and foreign epoch denied', () async {
    final h = Harness();
    final other = WorkspaceAdmission().activate(h.ticket.workspace);
    expect(failure(await h.capture.stage(other, h.current, command(h.current, [manual()]))),
      const AuthorizationFailure());
    final foreign = draft(scope: partition(epoch: 'epoch-b'));
    expect(failure(await h.capture.stage(h.ticket, foreign, command(foreign, [manual()]))),
      const AuthorizationFailure());
  });

  test('stale revision and noncurrent history rejected before source', () async {
    final source = Source((_, _) async => throw StateError('must not call'));
    final h = Harness(source: source);
    final original = h.current;
    final first = success(await h.stage([manual()]));
    h.current = first.candidate;
    expect(failure(await h.capture.stage(h.ticket, original, command(original, [manual('m2')]))),
      const ConflictFailure());
    expect(failure(await h.capture.stage(h.ticket, h.current, command(original, [manual('m2')]))),
      const ConflictFailure());
    expect(source.calls, 0);
  });

  test('duplicate retained evidence and cumulative cap reject entire batch', () async {
    final h = Harness(history: draft(evidence: List.generate(32, (i) =>
      ManualWorkEvidence(partition: partition(), evidenceId: 'e$i',
        capturedAt: anchor, namespace: WorkManualNamespace.vehicleLabel, literal: 'fixture'))));
    expect(failure(await h.stage([manual()])), const InvalidOperationFailure());
    final other = Harness();
    other.current = success(await other.stage([manual()])).candidate;
    expect(failure(await other.capture.stage(other.ticket, other.current,
      command(other.current, [manual()], next: 'r2'))), const ConflictFailure());
  });

  test('BAST typed and manual capture blocked outside installation before source', () async {
    final source = Source((_, _) async => throw StateError('must not call'));
    final h = Harness(source: source, history: draft(payload: MaintenanceWorkPayload()));
    expect(failure(await h.stage([pinned(WorkFixtureSelection.bast)])),
      const InvalidOperationFailure());
    expect(failure(await h.stage([CaptureManualWorkEvidence(evidenceId: 'm',
      namespace: WorkManualNamespace.bastLabel, literal: 'fixture')])),
      const InvalidOperationFailure());
    expect(source.calls, 0);
  });

  test('equivalent but different response request identity rejected', () async {
    final source = Source((r, _) async {
      final copy = WorkCaptureObservationRequest(command: r.command, item: r.item,
        observedAt: r.observedAt);
      return Result.ok(WorkCaptureObservationResponse(request: copy,
        evidence: WorkFixtureCatalog.evidence(copy)));
    });
    final h = Harness(source: source);
    expect(failure(await h.stage([pinned(WorkFixtureSelection.vehicleA)])),
      const InvalidResponseFailure());
  });

  test('source cannot substitute target, generation, or coverage', () async {
    for (final variant in ['target', 'generation', 'coverage']) {
      final source = Source((r, _) async {
        final expected = WorkFixtureCatalog.evidence(r) as VehicleWorkEvidence;
        return Result.ok(WorkCaptureObservationResponse(request: r,
          evidence: VehicleWorkEvidence(partition: expected.partition,
            evidenceId: expected.evidenceId, capturedAt: expected.capturedAt,
            generationId: variant == 'generation' ? 'other' : expected.generationId,
            window: expected.window,
            vehicle: variant == 'target' ? WorkFixtureVehicleId('other') : expected.vehicle,
            coverage: variant == 'coverage' ? WorkEvidenceCoverage.unverified : expected.coverage)));
      });
      final h = Harness(source: source);
      expect(failure(await h.stage([pinned(WorkFixtureSelection.vehicleA)])),
        const InvalidResponseFailure());
    }
  });

  test('wrong scope and timestamp in observed response fail closed', () async {
    for (final foreign in [true, false]) {
      final source = Source((r, _) async {
        final expected = WorkFixtureCatalog.evidence(r) as GpsWorkEvidence;
        return Result.ok(WorkCaptureObservationResponse(request: r,
          evidence: GpsWorkEvidence(partition: foreign ? partition(epoch: 'other') : expected.partition,
            evidenceId: expected.evidenceId, capturedAt: expected.capturedAt.add(
              Duration(microseconds: foreign ? 0 : 1)), generationId: expected.generationId,
            window: expected.window, gps: expected.gps)));
      });
      final h = Harness(source: source);
      expect(failure(await h.stage([pinned(WorkFixtureSelection.gpsA)])),
        const InvalidResponseFailure());
    }
  });

  test('failed second observation discards entire staged batch', () async {
    final source = Source((r, c) async {
      if (r.item.selection == WorkFixtureSelection.gpsA) {
        return const Result.error(NetworkFailure());
      }
      return const FixedSyntheticWorkObservationSource().observe(r, c);
    });
    final h = Harness(source: source);
    expect(failure(await h.stage([manual(), pinned(WorkFixtureSelection.vehicleA),
      pinned(WorkFixtureSelection.gpsA, 'e2')])), const NetworkFailure());
    expect(h.current.current.evidence, isEmpty);
    expect(source.signal?.isCancelled, isTrue);
  });

  test('revocation during await cancels signal and drops late result', () async {
    final pending = Completer<Result<WorkCaptureObservationResponse>>();
    final entered = Completer<WorkCaptureObservationRequest>();
    final source = Source((r, _) { entered.complete(r); return pending.future; });
    final h = Harness(source: source);
    final result = h.stage([pinned(WorkFixtureSelection.vehicleA)]);
    final request = await entered.future;
    h.capture.revoke();
    expect(source.signal?.isCancelled, isTrue);
    pending.complete(Result.ok(WorkCaptureObservationResponse(request: request,
      evidence: WorkFixtureCatalog.evidence(request))));
    expect(failure(await result), const CancelledFailure());
    expect(failure(await h.stage([manual()])), const AuthorizationFailure());
  });

  test('same workspace re-entry during await drops result and old ticket', () async {
    final pending = Completer<Result<WorkCaptureObservationResponse>>();
    final entered = Completer<WorkCaptureObservationRequest>();
    final h = Harness(source: Source((r, _) { entered.complete(r); return pending.future; }));
    final result = h.stage([pinned(WorkFixtureSelection.vehicleA)]);
    final request = await entered.future;
    h.admission.activate(h.ticket.workspace);
    pending.complete(Result.ok(WorkCaptureObservationResponse(request: request,
      evidence: WorkFixtureCatalog.evidence(request))));
    expect(failure(await result), const CancelledFailure());
    expect(failure(await h.stage([manual()])), const AuthorizationFailure());
  });

  test('busy stage and stale original during await cannot publish', () async {
    final pending = Completer<Result<WorkCaptureObservationResponse>>();
    final entered = Completer<WorkCaptureObservationRequest>();
    final source = Source((r, _) { entered.complete(r); return pending.future; });
    final h = Harness(source: source);
    final result = h.stage([pinned(WorkFixtureSelection.vehicleA)]);
    final request = await entered.future;
    expect(failure(await h.stage([manual()])), const InvalidOperationFailure());
    final original = h.current;
    h.current = original.apply(SaveCandidateWork(expected: original.current.identity,
      next: CandidateWorkRevisionId(work: original.identity, value: 'other'),
      recordedAt: anchor, payload: original.current.payload, appendEvidence: []));
    pending.complete(Result.ok(WorkCaptureObservationResponse(request: request,
      evidence: WorkFixtureCatalog.evidence(request))));
    expect(failure(await result), const ConflictFailure());
    expect(source.signal?.isCancelled, isTrue);
  });

  test('clock rollback on typed failure latches uncertainty across attempts', () async {
    final source = Source((_, _) async => const Result.error(NetworkFailure()));
    final h = Harness(source: source);
    var calls = 0;
    h.now = () => calls++ == 0 ? anchor.add(const Duration(seconds: 1)) : anchor;
    expect(failure(await h.stage([pinned(WorkFixtureSelection.vehicleA)])),
      const SecurityFailure());
    h.now = () => anchor.add(const Duration(seconds: 2));
    expect(failure(await h.stage([manual()])), const SecurityFailure());
  });

  test('local or throwing clock latches uncertainty without evidence', () async {
    for (final clock in <DateTime Function()>[() => DateTime(2026),
      () => throw StateError('fixture clock')]) {
      final h = Harness();
      h.now = clock;
      expect(failure(await h.stage([manual()])), const SecurityFailure());
      h.now = () => anchor;
      expect(failure(await h.stage([manual()])), const SecurityFailure());
    }
  });

  test('unexpected source programming error is not mislabeled as commit failure', () async {
    final source = Source((_, _) async => throw StateError('fixture fault'));
    final h = Harness(source: source);
    await expectLater(h.stage([pinned(WorkFixtureSelection.vehicleA)]), throwsStateError);
    expect(source.signal?.isCancelled, isTrue);
    expect(h.current.current.evidence, isEmpty);
    expect(success(await h.stage([manual()])).candidate.current.evidence, hasLength(1));
  });
}
