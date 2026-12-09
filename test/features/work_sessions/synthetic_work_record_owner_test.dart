import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/workspace_admission.dart';
import 'package:ottogo_fms_technician/features/work_sessions/data/synthetic_work_record_owner.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_history.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_identity.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_payload.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_candidate_ports.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_capture_requests.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/work_capture_source.dart';

final anchor = DateTime.utc(2026, 1, 1);
WorkCandidatePartition partition({String epoch = 'epoch-a'}) {
  final b = WorkCandidatePartition.fixtureBinding;
  return WorkCandidatePartition(binding: b, workspace: WorkspaceIdentity(
    owner: b.owner, organizationId: 'org-a', groupId: 'group-a', epoch: epoch));
}

CandidateWorkCommitOutcome outcome(Result<CandidateWorkCommitOutcome> r) =>
    (r as Ok<CandidateWorkCommitOutcome>).value;

final class FakeReceipt implements CandidateWorkReceipt {
  FakeReceipt(this.revision);
  @override
  final CandidateWorkRevisionId revision;
}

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
  Harness({SyntheticWorkObservationSource? source,
      int maxRoots = WorkCandidateLimits.maxRoots,
      int maxLogicalBytes = WorkCandidateLimits.maxStoreBytes,
      void Function(WorkFixtureCommitPoint)? commitProbe}) {
    ticket = admission.activate(scope.workspace);
    owner = SyntheticWorkMemoryOwner(partition: scope, admission: admission,
      ticket: ticket, clock: () => now(),
      source: source ?? const FixedSyntheticWorkObservationSource(),
      maxRoots: maxRoots, maxLogicalBytes: maxLogicalBytes, commitProbe: commitProbe);
    addTearDown(owner.close);
  }
  final scope = partition();
  final admission = WorkspaceAdmission();
  late final WorkspaceTicket ticket;
  late final SyntheticWorkMemoryOwner owner;
  DateTime Function() now = () => anchor;
  CandidateWorkId id([String value = 'work-a']) =>
      CandidateWorkId(partition: scope, value: value);
  CandidateWorkRevisionId rev([String value = 'r0', String work = 'work-a']) =>
      CandidateWorkRevisionId(work: id(work), value: value);
  CreateCandidateWork create([String work = 'work-a']) => CreateCandidateWork(
    initial: rev('r0', work), recordedAt: anchor,
    payload: CalibrationWorkPayload(pendingVolume: '1,'));
  EditCandidateWork edit({String expected = 'r0', String next = 'r1',
      String work = 'work-a', DateTime? at}) => EditCandidateWork(
    expected: rev(expected, work), next: rev(next, work), recordedAt: at ?? anchor,
    payload: CalibrationWorkPayload(pendingVolume: '-'));
  CaptureCandidateWorkEvidence capture({String expected = 'r0', String next = 'r1',
      List<WorkCaptureItem>? items}) => CaptureCandidateWorkEvidence(
    expected: rev(expected), next: rev(next), items: items ?? [
      CapturePinnedWorkEvidence(evidenceId: 'meter', selection: WorkFixtureSelection.hourmeter)]);
  Future<CandidateWorkReceipt?> receipt([String work = 'work-a']) async =>
      (await owner.readReceipt(ticket, id(work)) as Ok<CandidateWorkReceipt?>).value;
  Future<CandidateWorkRecoveryOutcome> reconcile(CandidateWorkRevisionId candidate,
      {WorkspaceTicket? using}) async =>
      (await owner.reconcileCommit(using ?? ticket, candidate)
        as Ok<CandidateWorkRecoveryOutcome>).value;
  Future<CandidateWorkReceipt?> qualified() async {
    expect(outcome(await owner.createDraft(ticket, CreateCandidateWork(
      initial: rev(), recordedAt: anchor, payload: CalibrationWorkPayload(notes: 'fixture')))),
      CandidateWorkCommitOutcome.committedCurrent);
    expect(outcome(await owner.captureEvidence(ticket, capture(), receipt: await receipt())),
      CandidateWorkCommitOutcome.committedCurrent);
    return receipt();
  }
  CompleteCandidateWork finish() => CompleteCandidateWork(
    expected: rev('r1'), next: rev('done'), recordedAt: anchor,
    policy: const SyntheticWorkCompletionPolicy(), unverifiedEvidenceReviewed: true);
  Future<void> seed([String work = 'work-a']) async {
    expect(outcome(await owner.createDraft(ticket, create(work))),
      CandidateWorkCommitOutcome.committedCurrent);
  }
}

void main() {
  test('unknown create before commit reconciles exact absence without replay', () async {
    var armed = true, probes = 0;
    final h = Harness(commitProbe: (point) {
      probes++;
      if (armed && point == WorkFixtureCommitPoint.beforeCommit) {
        armed = false;
        throw const WorkFixtureCommitInterruption();
      }
    });
    expect(outcome(await h.owner.createDraft(h.ticket, h.create())),
      CandidateWorkCommitOutcome.requiresReview);
    expect(outcome(await h.owner.createDraft(h.ticket, h.create('other'))),
      CandidateWorkCommitOutcome.requiresReview);
    expect((await h.owner.readReceipt(h.ticket, h.id()) as Err<CandidateWorkReceipt?>).failure,
      const StorageFailure());
    expect(await h.reconcile(h.rev('wrong')), CandidateWorkRecoveryOutcome.wrongCandidate);
    expect(await h.reconcile(h.rev()), CandidateWorkRecoveryOutcome.priorVerified);
    expect(await h.receipt(), isNull);
    expect(await h.reconcile(h.rev()), CandidateWorkRecoveryOutcome.noPending);
    expect(probes, 1);
    expect(outcome(await h.owner.createDraft(h.ticket, CreateCandidateWork(
      initial: h.rev('new'), recordedAt: anchor, payload: CalibrationWorkPayload()))),
      CandidateWorkCommitOutcome.committedCurrent);
  });

  test('unknown create after commit resolves candidate and never creates duplicate', () async {
    var armed = true, probes = 0;
    final h = Harness(commitProbe: (point) {
      probes++;
      if (armed && point == WorkFixtureCommitPoint.afterCommit) {
        armed = false;
        throw const WorkFixtureCommitInterruption();
      }
    });
    expect(outcome(await h.owner.createDraft(h.ticket, h.create())),
      CandidateWorkCommitOutcome.requiresReview);
    expect(await h.reconcile(h.rev()), CandidateWorkRecoveryOutcome.candidateVerified);
    expect((await h.receipt())?.revision, h.rev());
    expect(outcome(await h.owner.createDraft(h.ticket, h.create())),
      CandidateWorkCommitOutcome.alreadyExists);
    expect(probes, 2);
  });

  test('unknown edit before commit reissues all receipts only after prior verification', () async {
    var armed = false;
    final h = Harness(commitProbe: (point) {
      if (armed && point == WorkFixtureCommitPoint.beforeCommit) {
        armed = false;
        throw const WorkFixtureCommitInterruption();
      }
    });
    await h.seed();
    await h.seed('other');
    final first = await h.receipt(), other = await h.receipt('other');
    armed = true;
    expect(outcome(await h.owner.changeDraft(h.ticket, h.edit(), receipt: first)),
      CandidateWorkCommitOutcome.requiresReview);
    expect(await h.reconcile(h.rev('r1')), CandidateWorkRecoveryOutcome.priorVerified);
    final current = await h.receipt(), refreshed = await h.receipt('other');
    expect(current?.revision, h.rev());
    expect(current, isNot(same(first)));
    expect(refreshed, isNot(same(other)));
    expect(outcome(await h.owner.changeDraft(h.ticket, h.edit(next: 'r2'), receipt: first)),
      CandidateWorkCommitOutcome.staleRevision);
    expect(outcome(await h.owner.changeDraft(h.ticket, h.edit(next: 'r2'), receipt: current)),
      CandidateWorkCommitOutcome.committedCurrent);
  });

  test('unknown evidence after commit reconciles without source reinvocation', () async {
    var armed = false;
    final source = Source((r, _) async => Result.ok(WorkCaptureObservationResponse(
      request: r, evidence: WorkFixtureCatalog.evidence(r))));
    final h = Harness(source: source, commitProbe: (point) {
      if (armed && point == WorkFixtureCommitPoint.afterCommit) {
        armed = false;
        throw const WorkFixtureCommitInterruption();
      }
    });
    await h.seed();
    final first = await h.receipt();
    armed = true;
    expect(outcome(await h.owner.captureEvidence(h.ticket, h.capture(), receipt: first)),
      CandidateWorkCommitOutcome.requiresReview);
    expect(await h.reconcile(h.rev('r1')), CandidateWorkRecoveryOutcome.candidateVerified);
    expect(source.calls, 1);
    final next = await h.receipt();
    expect(next?.revision, h.rev('r1'));
    expect(outcome(await h.owner.captureEvidence(h.ticket,
      h.capture(expected: 'r1', next: 'r2'), receipt: next)),
      CandidateWorkCommitOutcome.invalidIntent);
    expect(source.calls, 1);
  });

  test('terminal acknowledgement loss reconciles exact marker and immutable completion', () async {
    var armed = false;
    final h = Harness(commitProbe: (point) {
      if (armed && point == WorkFixtureCommitPoint.afterCommit) {
        armed = false;
        throw const WorkFixtureCommitInterruption();
      }
    });
    final draft = await h.qualified();
    armed = true;
    expect(outcome(await h.owner.completeLocally(h.ticket, h.finish(), receipt: draft)),
      CandidateWorkCommitOutcome.requiresReview);
    expect(await h.reconcile(h.rev('done')), CandidateWorkRecoveryOutcome.candidateVerified);
    final terminal = await h.receipt();
    expect(terminal?.revision, h.rev('done'));
    expect(outcome(await h.owner.changeDraft(h.ticket,
      h.edit(expected: 'done', next: 'later'), receipt: terminal)),
      CandidateWorkCommitOutcome.staleRevision);
    expect(outcome(await h.owner.completeLocally(h.ticket, h.finish(), receipt: draft)),
      CandidateWorkCommitOutcome.staleRevision);
  });

  test('terminal precommit interruption preserves draft and removes marker atomically', () async {
    var armed = false;
    final h = Harness(commitProbe: (point) {
      if (armed && point == WorkFixtureCommitPoint.beforeCommit) {
        armed = false;
        throw const WorkFixtureCommitInterruption();
      }
    });
    final draft = await h.qualified();
    armed = true;
    expect(outcome(await h.owner.completeLocally(h.ticket, h.finish(), receipt: draft)),
      CandidateWorkCommitOutcome.requiresReview);
    expect(await h.reconcile(h.rev('done')), CandidateWorkRecoveryOutcome.priorVerified);
    final fresh = await h.receipt();
    expect(fresh?.revision, h.rev('r1'));
    expect(fresh, isNot(same(draft)));
    expect(outcome(await h.owner.completeLocally(h.ticket, h.finish(), receipt: draft)),
      CandidateWorkCommitOutcome.staleRevision);
    expect(outcome(await h.owner.changeDraft(h.ticket,
      h.edit(expected: 'r1', next: 'r2'), receipt: fresh)),
      CandidateWorkCommitOutcome.committedCurrent);
  });

  test('known commit revoked after transaction returns is hidden, never rollback', () async {
    late Harness h;
    var armed = false;
    h = Harness(commitProbe: (point) {
      if (armed && point == WorkFixtureCommitPoint.afterCommit) h.owner.revoke();
    });
    final draft = await h.qualified();
    armed = true;
    expect(outcome(await h.owner.completeLocally(h.ticket, h.finish(), receipt: draft)),
      CandidateWorkCommitOutcome.committedHidden);
    expect((await h.owner.readReceipt(h.ticket, h.id()) as Err<CandidateWorkReceipt?>).failure,
      const AuthorizationFailure());
    expect(await h.reconcile(h.rev('done')), CandidateWorkRecoveryOutcome.denied);
  });

  test('revocation before commit does not claim a committed outcome', () async {
    late Harness h;
    h = Harness(commitProbe: (point) {
      if (point == WorkFixtureCommitPoint.beforeCommit) h.owner.revoke();
    });
    expect(outcome(await h.owner.createDraft(h.ticket, h.create())),
      CandidateWorkCommitOutcome.denied);
    expect(await h.reconcile(h.rev()), CandidateWorkRecoveryOutcome.denied);
  });

  test('unknown after commit with re-entry remains inaccessible to both tickets', () async {
    late Harness h;
    late WorkspaceTicket newer;
    h = Harness(commitProbe: (point) {
      if (point == WorkFixtureCommitPoint.afterCommit) {
        newer = h.admission.activate(h.scope.workspace);
        throw const WorkFixtureCommitInterruption();
      }
    });
    expect(outcome(await h.owner.createDraft(h.ticket, h.create())),
      CandidateWorkCommitOutcome.denied);
    expect(await h.reconcile(h.rev()), CandidateWorkRecoveryOutcome.denied);
    expect(await h.reconcile(h.rev(), using: newer), CandidateWorkRecoveryOutcome.denied);
  });

  test('recovery checks ticket and scope before busy or pending, serializes inspection', () async {
    var armed = true;
    final h = Harness(commitProbe: (point) {
      if (armed && point == WorkFixtureCommitPoint.afterCommit) {
        armed = false;
        throw const WorkFixtureCommitInterruption();
      }
    });
    expect(outcome(await h.owner.createDraft(h.ticket, h.create())),
      CandidateWorkCommitOutcome.requiresReview);
    final foreign = WorkspaceAdmission().activate(h.scope.workspace);
    expect(await h.reconcile(h.rev(), using: foreign), CandidateWorkRecoveryOutcome.denied);
    final wrongScope = CandidateWorkRevisionId(work: CandidateWorkId(
      partition: partition(epoch: 'epoch-b'), value: 'work-a'), value: 'r0');
    expect(await h.reconcile(wrongScope), CandidateWorkRecoveryOutcome.denied);
    final recovery = h.reconcile(h.rev());
    expect(await h.reconcile(h.rev()), CandidateWorkRecoveryOutcome.busy);
    expect(outcome(await h.owner.createDraft(h.ticket, h.create('other'))),
      CandidateWorkCommitOutcome.busy);
    expect(await recovery, CandidateWorkRecoveryOutcome.candidateVerified);
  });

  test('clock rollback while pending hard-latches even when clock restored', () async {
    final h = Harness(commitProbe: (point) {
      if (point == WorkFixtureCommitPoint.afterCommit) throw const WorkFixtureCommitInterruption();
    });
    expect(outcome(await h.owner.createDraft(h.ticket, h.create())),
      CandidateWorkCommitOutcome.requiresReview);
    h.now = () => anchor.subtract(const Duration(microseconds: 1));
    expect(await h.reconcile(h.rev()), CandidateWorkRecoveryOutcome.requiresReview);
    h.now = () => anchor;
    expect(await h.reconcile(h.rev()), CandidateWorkRecoveryOutcome.requiresReview);
  });

  test('arbitrary programming failure at commit seam never becomes recoverable', () async {
    final h = Harness(commitProbe: (point) {
      if (point == WorkFixtureCommitPoint.afterCommit) throw StateError('fixture unexpected fault');
    });
    await expectLater(h.owner.createDraft(h.ticket, h.create()), throwsStateError);
    expect(await h.reconcile(h.rev()), CandidateWorkRecoveryOutcome.requiresReview);
  });

  test('absence, create and duplicate create preserve exact receipt', () async {
    final h = Harness();
    expect(await h.receipt(), isNull);
    await h.seed();
    final token = await h.receipt();
    expect(token?.revision, h.rev());
    expect(outcome(await h.owner.createDraft(h.ticket, h.create())),
      CandidateWorkCommitOutcome.alreadyExists);
    expect(await h.receipt(), same(token));
  });

  test('forged, absent and stale receipt cannot edit; valid edit rotates', () async {
    final h = Harness();
    await h.seed();
    final token = (await h.receipt())!;
    for (final fake in [null, FakeReceipt(h.rev())]) {
      expect(outcome(await h.owner.changeDraft(h.ticket, h.edit(), receipt: fake)),
        CandidateWorkCommitOutcome.staleRevision);
    }
    expect(outcome(await h.owner.changeDraft(h.ticket, h.edit(), receipt: token)),
      CandidateWorkCommitOutcome.committedCurrent);
    final next = (await h.receipt())!;
    expect(next.revision, h.rev('r1'));
    expect(next, isNot(same(token)));
    expect(outcome(await h.owner.changeDraft(h.ticket,
      h.edit(expected: 'r1', next: 'r2'), receipt: token)),
      CandidateWorkCommitOutcome.staleRevision);
    expect(outcome(await h.owner.changeDraft(h.ticket,
      h.edit(expected: 'r1', next: 'r0'), receipt: next)),
      CandidateWorkCommitOutcome.staleRevision);
    expect(await h.receipt(), same(next));
  });

  test('wrong ticket, epoch and another owner receipt denied or stale', () async {
    final h = Harness(), other = Harness();
    await h.seed();
    await other.seed();
    final foreign = CandidateWorkId(partition: partition(epoch: 'epoch-b'), value: 'work-a');
    expect((await h.owner.readReceipt(h.ticket, foreign) as Err<CandidateWorkReceipt?>).failure,
      const AuthorizationFailure());
    expect(outcome(await h.owner.createDraft(other.ticket, h.create())),
      CandidateWorkCommitOutcome.denied);
    expect(outcome(await h.owner.changeDraft(h.ticket, h.edit(), receipt: await other.receipt())),
      CandidateWorkCommitOutcome.staleRevision);
  });

  test('root budget and receipts isolated across roots', () async {
    final h = Harness(maxRoots: 2);
    await h.seed();
    await h.seed('work-b');
    final a = await h.receipt(), b = await h.receipt('work-b');
    expect(outcome(await h.owner.createDraft(h.ticket, h.create('work-c'))),
      CandidateWorkCommitOutcome.invalidIntent);
    expect(await h.receipt('work-c'), isNull);
    expect(outcome(await h.owner.changeDraft(h.ticket, h.edit(), receipt: b)),
      CandidateWorkCommitOutcome.staleRevision);
    expect(outcome(await h.owner.changeDraft(h.ticket, h.edit(), receipt: a)),
      CandidateWorkCommitOutcome.committedCurrent);
    expect(await h.receipt('work-b'), same(b));
  });

  test('exact aggregate budget before staging, no source call or receipt rotation', () async {
    final source = Source((_, _) async => throw StateError('must not call'));
    final p = partition();
    final initial = CandidateWorkHistory.start(initial: CandidateWorkRevisionId(
      work: CandidateWorkId(partition: p, value: 'work-a'), value: 'r0'),
      recordedAt: anchor, payload: CalibrationWorkPayload(pendingVolume: '1,'), evidence: []);
    final h = Harness(source: source, maxLogicalBytes: initial.logicalBytes);
    await h.seed();
    final token = await h.receipt();
    expect(outcome(await h.owner.captureEvidence(h.ticket, h.capture(), receipt: token)),
      CandidateWorkCommitOutcome.invalidIntent);
    expect(source.calls, 0);
    expect(await h.receipt(), same(token));
    expect(outcome(await h.owner.changeDraft(h.ticket, h.edit(), receipt: token)),
      CandidateWorkCommitOutcome.invalidIntent);
    expect(outcome(await h.owner.createDraft(h.ticket, h.create('other'))),
      CandidateWorkCommitOutcome.invalidIntent);
  });

  test('capture persists one new revision; edit keeps evidence and prevents reuse', () async {
    final h = Harness();
    await h.seed();
    final first = await h.receipt();
    expect(outcome(await h.owner.captureEvidence(h.ticket, h.capture(), receipt: first)),
      CandidateWorkCommitOutcome.committedCurrent);
    final second = await h.receipt();
    expect(second?.revision, h.rev('r1'));
    expect(outcome(await h.owner.changeDraft(h.ticket,
      h.edit(expected: 'r1', next: 'r2'), receipt: second)),
      CandidateWorkCommitOutcome.committedCurrent);
    final third = await h.receipt();
    expect(outcome(await h.owner.captureEvidence(h.ticket,
      h.capture(expected: 'r2', next: 'r3'), receipt: third)),
      CandidateWorkCommitOutcome.invalidIntent);
    expect(await h.receipt(), same(third));
  });

  test('future and older request timestamps rejected without rotating receipt', () async {
    final h = Harness();
    await h.seed();
    final token = await h.receipt();
    for (final time in [anchor.add(const Duration(seconds: 1)),
        anchor.subtract(const Duration(seconds: 1))]) {
      expect(outcome(await h.owner.changeDraft(h.ticket, h.edit(at: time), receipt: token)),
        CandidateWorkCommitOutcome.invalidIntent);
    }
    expect(await h.receipt(), same(token));
  });

  test('typed source failure does not change prior receipt or history', () async {
    final source = Source((_, _) async => const Result.error(NetworkFailure()));
    final h = Harness(source: source);
    await h.seed();
    final token = await h.receipt();
    final result = await h.owner.captureEvidence(h.ticket, h.capture(), receipt: token);
    expect((result as Err<CandidateWorkCommitOutcome>).failure, const NetworkFailure());
    expect(await h.receipt(), same(token));
    expect(outcome(await h.owner.changeDraft(h.ticket, h.edit(), receipt: token)),
      CandidateWorkCommitOutcome.committedCurrent);
  });

  test('one in-flight operation blocks edits and reads; wrong ticket remains denied', () async {
    final entered = Completer<WorkCaptureObservationRequest>();
    final pending = Completer<Result<WorkCaptureObservationResponse>>();
    final source = Source((r, _) { entered.complete(r); return pending.future; });
    final h = Harness(source: source);
    await h.seed();
    final token = await h.receipt();
    final result = h.owner.captureEvidence(h.ticket, h.capture(), receipt: token);
    final request = await entered.future;
    expect(outcome(await h.owner.changeDraft(h.ticket, h.edit(), receipt: token)),
      CandidateWorkCommitOutcome.busy);
    expect((await h.owner.readReceipt(h.ticket, h.id()) as Err<CandidateWorkReceipt?>).failure,
      const InvalidOperationFailure());
    final other = WorkspaceAdmission().activate(h.scope.workspace);
    expect(outcome(await h.owner.createDraft(other, h.create())),
      CandidateWorkCommitOutcome.denied);
    pending.complete(Result.ok(WorkCaptureObservationResponse(request: request,
      evidence: WorkFixtureCatalog.evidence(request))));
    expect(outcome(await result), CandidateWorkCommitOutcome.committedCurrent);
  });

  test('revoke and drain close wait for pending source, discard late response', () async {
    final entered = Completer<WorkCaptureObservationRequest>();
    final pending = Completer<Result<WorkCaptureObservationResponse>>();
    final source = Source((r, _) { entered.complete(r); return pending.future; });
    final h = Harness(source: source);
    await h.seed();
    final token = await h.receipt();
    final result = h.owner.captureEvidence(h.ticket, h.capture(), receipt: token);
    final request = await entered.future;
    final closing = h.owner.close();
    expect(h.owner.close(), same(closing));
    expect(source.signal?.isCancelled, isTrue);
    expect((await h.owner.readReceipt(h.ticket, h.id()) as Err<CandidateWorkReceipt?>).failure,
      const AuthorizationFailure());
    pending.complete(Result.ok(WorkCaptureObservationResponse(request: request,
      evidence: WorkFixtureCatalog.evidence(request))));
    expect(outcome(await result), CandidateWorkCommitOutcome.denied);
    await closing;
    expect(outcome(await h.owner.createDraft(h.ticket, h.create('other'))),
      CandidateWorkCommitOutcome.denied);
  });

  test('same-workspace re-entry cannot reuse owner or receipt', () async {
    final h = Harness();
    await h.seed();
    final token = await h.receipt();
    final newer = h.admission.activate(h.scope.workspace);
    expect(outcome(await h.owner.changeDraft(h.ticket, h.edit(), receipt: token)),
      CandidateWorkCommitOutcome.denied);
    expect(outcome(await h.owner.changeDraft(newer, h.edit(), receipt: token)),
      CandidateWorkCommitOutcome.denied);
  });

  test('shared clock rollback across roots latches review', () async {
    final h = Harness();
    await h.seed();
    h.now = () => anchor.subtract(const Duration(microseconds: 1));
    expect(outcome(await h.owner.createDraft(h.ticket, h.create('other'))),
      CandidateWorkCommitOutcome.requiresReview);
    h.now = () => anchor;
    expect((await h.owner.readReceipt(h.ticket, h.id()) as Err<CandidateWorkReceipt?>).failure,
      const StorageFailure());
    expect(outcome(await h.owner.createDraft(h.ticket, h.create('other'))),
      CandidateWorkCommitOutcome.requiresReview);
  });

  test('clock failure inside capture latches owner-wide review', () async {
    late Harness h;
    final source = Source((r, _) async {
      h.now = () => anchor.subtract(const Duration(seconds: 1));
      return Result.ok(WorkCaptureObservationResponse(request: r,
        evidence: WorkFixtureCatalog.evidence(r)));
    });
    h = Harness(source: source);
    await h.seed();
    final token = await h.receipt();
    expect(outcome(await h.owner.captureEvidence(h.ticket, h.capture(), receipt: token)),
      CandidateWorkCommitOutcome.requiresReview);
    h.now = () => anchor;
    expect((await h.owner.readReceipt(h.ticket, h.id()) as Err<CandidateWorkReceipt?>).failure,
      const StorageFailure());
  });

  test('unexpected source error latches review without swallowing programming fault', () async {
    final source = Source((_, _) async => throw StateError('fixture fault'));
    final h = Harness(source: source);
    await h.seed();
    final token = await h.receipt();
    await expectLater(h.owner.captureEvidence(h.ticket, h.capture(), receipt: token),
      throwsStateError);
    expect(outcome(await h.owner.changeDraft(h.ticket, h.edit(), receipt: token)),
      CandidateWorkCommitOutcome.requiresReview);
  });

  test('calibration completion requires exact receipt and review, then becomes terminal', () async {
    final h = Harness();
    await h.seed();
    final first = await h.receipt();
    final capture = h.capture();
    expect(outcome(await h.owner.captureEvidence(h.ticket, capture, receipt: first)),
      CandidateWorkCommitOutcome.committedCurrent);
    final second = await h.receipt();
    expect(outcome(await h.owner.changeDraft(h.ticket, EditCandidateWork(
      expected: h.rev('r1'), next: h.rev('r2'), recordedAt: anchor,
      payload: CalibrationWorkPayload(notes: 'fixture completed measurement')), receipt: second)),
      CandidateWorkCommitOutcome.committedCurrent);
    final third = await h.receipt();
    CompleteCandidateWork finish(bool review, {String next = 'done'}) => CompleteCandidateWork(
      expected: h.rev('r2'), next: h.rev(next), recordedAt: anchor,
      policy: const SyntheticWorkCompletionPolicy(), unverifiedEvidenceReviewed: review);
    expect(outcome(await h.owner.completeLocally(h.ticket, finish(true), receipt: second)),
      CandidateWorkCommitOutcome.staleRevision);
    expect(outcome(await h.owner.completeLocally(h.ticket, finish(false), receipt: third)),
      CandidateWorkCommitOutcome.invalidIntent);
    expect(await h.receipt(), same(third));
    expect(outcome(await h.owner.completeLocally(h.ticket, finish(true), receipt: third)),
      CandidateWorkCommitOutcome.committedCurrent);
    final terminal = await h.receipt();
    expect(terminal?.revision, h.rev('done'));
    expect(terminal, isNot(same(third)));
    expect(outcome(await h.owner.changeDraft(h.ticket,
      h.edit(expected: 'done', next: 'later'), receipt: terminal)),
      CandidateWorkCommitOutcome.staleRevision);
    expect(outcome(await h.owner.captureEvidence(h.ticket,
      h.capture(expected: 'done', next: 'later'), receipt: terminal)),
      CandidateWorkCommitOutcome.staleRevision);
    expect(outcome(await h.owner.completeLocally(h.ticket, finish(true), receipt: third)),
      CandidateWorkCommitOutcome.staleRevision);
    expect(outcome(await h.owner.createDraft(h.ticket, h.create())),
      CandidateWorkCommitOutcome.alreadyExists);
    expect(await h.receipt(), same(terminal));
    await h.seed('other');
  });

  test('completion is rejected if terminal revision exceeds aggregate budget', () async {
    final p = partition();
    final identity = CandidateWorkId(partition: p, value: 'work-a');
    CandidateWorkRevisionId rev(String value) => CandidateWorkRevisionId(work: identity, value: value);
    final payload = CalibrationWorkPayload(notes: 'fixture');
    final initial = CandidateWorkHistory.start(initial: rev('r0'), recordedAt: anchor,
      payload: payload, evidence: []);
    final item = CapturePinnedWorkEvidence(evidenceId: 'meter', selection: WorkFixtureSelection.hourmeter);
    final command = CaptureCandidateWorkEvidence(expected: rev('r0'), next: rev('r1'), items: [item]);
    final evidence = WorkFixtureCatalog.evidence(WorkCaptureObservationRequest(
      command: command, item: item, observedAt: anchor));
    final draft = initial.apply(SaveCandidateWork(expected: rev('r0'), next: rev('r1'),
      recordedAt: anchor, payload: payload, appendEvidence: [evidence]));
    final h = Harness(maxLogicalBytes: draft.logicalBytes);
    expect(outcome(await h.owner.createDraft(h.ticket, CreateCandidateWork(
      initial: rev('r0'), recordedAt: anchor, payload: payload))),
      CandidateWorkCommitOutcome.committedCurrent);
    expect(outcome(await h.owner.captureEvidence(h.ticket, command, receipt: await h.receipt())),
      CandidateWorkCommitOutcome.committedCurrent);
    final token = await h.receipt();
    expect(outcome(await h.owner.completeLocally(h.ticket, CompleteCandidateWork(
      expected: rev('r1'), next: rev('done'), recordedAt: anchor,
      policy: const SyntheticWorkCompletionPolicy(), unverifiedEvidenceReviewed: true),
      receipt: token)), CandidateWorkCommitOutcome.invalidIntent);
    expect(await h.receipt(), same(token));
  });

  test('completion while capture is pending is busy, with no receipt rotation', () async {
    final entered = Completer<WorkCaptureObservationRequest>();
    final pending = Completer<Result<WorkCaptureObservationResponse>>();
    final source = Source((r, _) { entered.complete(r); return pending.future; });
    final h = Harness(source: source);
    await h.seed();
    final token = await h.receipt();
    final result = h.owner.captureEvidence(h.ticket, h.capture(), receipt: token);
    final request = await entered.future;
    expect(outcome(await h.owner.completeLocally(h.ticket, CompleteCandidateWork(
      expected: h.rev(), next: h.rev('done'), recordedAt: anchor,
      policy: const SyntheticWorkCompletionPolicy(), unverifiedEvidenceReviewed: true),
      receipt: token)), CandidateWorkCommitOutcome.busy);
    pending.complete(Result.ok(WorkCaptureObservationResponse(request: request,
      evidence: WorkFixtureCatalog.evidence(request))));
    expect(outcome(await result), CandidateWorkCommitOutcome.committedCurrent);
    expect((await h.receipt())?.revision, h.rev('r1'));
  });

  test('incomplete draft cannot complete and retains receipt', () async {
    final h = Harness();
    await h.seed();
    final token = await h.receipt();
    expect(outcome(await h.owner.completeLocally(h.ticket, CompleteCandidateWork(
      expected: h.rev(), next: h.rev('done'), recordedAt: anchor,
      policy: const SyntheticWorkCompletionPolicy(), unverifiedEvidenceReviewed: true),
      receipt: token)), CandidateWorkCommitOutcome.invalidIntent);
    expect(await h.receipt(), same(token));
  });
}
