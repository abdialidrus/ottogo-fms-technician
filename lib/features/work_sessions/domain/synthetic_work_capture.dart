import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/storage/domain/workspace_admission.dart';
import 'work_candidate_evidence.dart';
import 'work_candidate_history.dart';
import 'work_candidate_identity.dart';
import 'work_candidate_payload.dart';
import 'work_capture_requests.dart';
import 'work_capture_source.dart';

final class _Abort implements Exception {
  const _Abort(this.failure);
  final Failure failure;
}

/// Memory-only stage, not a commit receipt. Future owner must revalidate the
/// original history/receipt and perform CAS in a private transaction.
final class StagedWorkCapture {
  const StagedWorkCapture._(this.command, this.original, this.change, this.candidate);
  final CaptureCandidateWorkEvidence command;
  final CandidateWorkHistory original;
  final SaveCandidateWork change;
  final CandidateWorkHistory candidate;
  @override
  String toString() => 'StagedWorkCapture(redacted)';
}

/// Fixture staging owned by the future serialized work owner. The current
/// history callback is an in-process check, not persistence or authorization.
/// No writes, publication, external lookup or integration.
final class SyntheticWorkCapture {
  SyntheticWorkCapture({required WorkCandidatePartition partition,
    required WorkspaceAdmission admission, required WorkspaceTicket ticket,
    required SyntheticWorkObservationSource source,
    required DateTime Function() clock,
    required bool Function(CandidateWorkHistory) isCurrent})
    : _partition = partition, _admission = admission, _ticket = ticket,
      _source = source, _clock = clock, _isCurrent = isCurrent {
    if (partition.binding != WorkCandidatePartition.fixtureBinding ||
        ticket.workspace != partition.workspace) {
      throw ArgumentError('Invalid work capture owner binding.');
    }
  }

  final WorkCandidatePartition _partition;
  final WorkspaceAdmission _admission;
  final WorkspaceTicket _ticket;
  final SyntheticWorkObservationSource _source;
  final DateTime Function() _clock;
  final bool Function(CandidateWorkHistory) _isCurrent;
  void Function()? _cancel;
  bool _revoked = false;
  bool _clockUncertain = false;
  DateTime? _highWater;

  bool get _admitted => !_revoked && _admission.accepts(_ticket, _partition.workspace);

  void revoke() {
    _revoked = true;
    _cancel?.call();
  }

  void _guard(CandidateWorkHistory original) {
    if (!_admitted) throw const _Abort(CancelledFailure());
    final current = _isCurrent(original);
    if (!_admitted) throw const _Abort(CancelledFailure());
    if (!current) throw const _Abort(ConflictFailure());
  }

  DateTime _observe(CandidateWorkHistory original) {
    _guard(original);
    final DateTime now;
    try {
      now = _clock();
    } on Object {
      _clockUncertain = true;
      throw const _Abort(SecurityFailure());
    }
    _guard(original);
    if (!now.isUtc || now.isBefore(original.current.recordedAt) ||
        (_highWater != null && now.isBefore(_highWater!))) {
      _clockUncertain = true;
    }
    if (_clockUncertain) throw const _Abort(SecurityFailure());
    _highWater = now;
    return now;
  }

  static bool _bast(WorkCaptureItem item) => switch (item) {
    CaptureManualWorkEvidence m => m.namespace == WorkManualNamespace.bastLabel,
    CapturePinnedWorkEvidence p => p.selection == WorkFixtureSelection.bast,
  };

  Future<Result<StagedWorkCapture>> stage(WorkspaceTicket ticket,
      CandidateWorkHistory original, CaptureCandidateWorkEvidence command) async {
    if (!identical(ticket, _ticket) || !_admitted ||
        original.identity.partition != _partition ||
        command.expected.work.partition != _partition) {
      return const Result.error(AuthorizationFailure());
    }
    if (_cancel != null) return const Result.error(InvalidOperationFailure());
    if (_clockUncertain) return const Result.error(SecurityFailure());
    final (signal, cancel) = WorkCaptureCancellation.create();
    _cancel = cancel;
    try {
      _guard(original);
      if (original.current.identity != command.expected ||
          original.current.state != CandidateWorkState.draft ||
          original.revisions.any((r) => r.identity == command.next)) {
        throw const _Abort(ConflictFailure());
      }
      if (original.revisions.length >= WorkCandidateLimits.maxRevisions ||
          original.current.evidence.length + command.items.length >
              WorkCandidateLimits.maxEvidence) {
        throw const _Abort(InvalidOperationFailure());
      }
      for (final item in command.items) {
        if (original.current.evidence.containsKey(item.evidenceId)) {
          throw const _Abort(ConflictFailure());
        }
        if (original.current.payload.kind != CandidateWorkKind.installation &&
            _bast(item)) {
          throw const _Abort(InvalidOperationFailure());
        }
      }

      final additions = <WorkEvidence>[];
      for (final item in command.items) {
        final at = _observe(original);
        switch (item) {
          case CaptureManualWorkEvidence m:
            additions.add(ManualWorkEvidence(partition: _partition,
              evidenceId: m.evidenceId, capturedAt: at, namespace: m.namespace,
              literal: m.literal));
          case CapturePinnedWorkEvidence p:
            final request = WorkCaptureObservationRequest(
              command: command, item: p, observedAt: at);
            _guard(original);
            final result = await _source.observe(request, signal);
            _guard(original);
            // Even a typed failed response advances the observed clock.
            _observe(original);
            if (result is Err<WorkCaptureObservationResponse>) {
              throw _Abort(result.failure);
            }
            final response = (result as Ok<WorkCaptureObservationResponse>).value;
            if (!identical(response.request, request) ||
                !WorkFixtureCatalog.matches(request, response.evidence)) {
              throw const _Abort(InvalidResponseFailure());
            }
            additions.add(response.evidence);
        }
      }
      final recordedAt = _observe(original);
      final change = SaveCandidateWork(expected: command.expected, next: command.next,
        recordedAt: recordedAt, payload: original.current.payload,
        appendEvidence: additions);
      final CandidateWorkHistory candidate;
      try {
        candidate = original.apply(change);
      } on ArgumentError {
        // After structural validation, remaining domain budget/transition
        // rejection is a local invalid operation; no partial stage escapes.
        throw const _Abort(InvalidOperationFailure());
      }
      _guard(original);
      return Result.ok(StagedWorkCapture._(command, original, change, candidate));
    } on _Abort catch (abort) {
      cancel();
      return Result.error(_admitted ? abort.failure : const CancelledFailure());
    } on ArgumentError {
      cancel();
      return Result.error(_admitted
          ? const InvalidResponseFailure() : const CancelledFailure());
    } on Object {
      cancel();
      if (!_admitted) return const Result.error(CancelledFailure());
      rethrow;
    } finally {
      _cancel = null;
    }
  }
}
