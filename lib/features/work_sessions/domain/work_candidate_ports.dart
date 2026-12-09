import '../../../core/domain/result/result.dart';
import '../../../core/storage/domain/workspace_admission.dart';
import 'work_candidate_history.dart';
import 'work_candidate_identity.dart';
import 'work_candidate_payload.dart';
import 'work_capture_requests.dart';

import 'work_candidate_projection.dart';
import 'work_candidate_read_tokens.dart';

export 'work_candidate_read_tokens.dart';

/// Deliberately distinct from a revision id or ordinal zero.
final class CreateCandidateWork {
  CreateCandidateWork({required this.initial, required DateTime recordedAt,
    required this.payload})
    : recordedAt = WorkCandidateLimits.utc(recordedAt);
  final CandidateWorkRevisionId initial;
  final DateTime recordedAt;
  final CandidateWorkPayload payload;
}

/// Caller may edit text; only the owner constructs evidence-bearing transitions.
/// Capture requests use a separate typed command.
final class EditCandidateWork {
  EditCandidateWork({required this.expected, required this.next,
    required DateTime recordedAt, required this.payload})
    : recordedAt = WorkCandidateLimits.utc(recordedAt) {
    if (expected.work != next.work || expected == next) {
      throw ArgumentError('Invalid work edit transition.');
    }
  }
  final CandidateWorkRevisionId expected, next;
  final DateTime recordedAt;
  final CandidateWorkPayload payload;
}

enum CandidateWorkCommitOutcome {
  denied, busy, alreadyExists, staleRevision, invalidIntent,
  committedCurrent, committedHidden, requiresReview,
}

/// Read-only reconciliation of one uncertain attempt in the same open owner.
enum CandidateWorkRecoveryOutcome {
  denied, busy, noPending, wrongCandidate, priorVerified, candidateVerified, requiresReview,
}

/// Owner must source fabricated evidence internally, verify ticket and exact
/// absence/CAS, retain prior history and enforce root/store-wide budgets.
/// Synthetic only. No actual authorization or transport.
abstract interface class SyntheticWorkRecordOwner {
  Future<Result<CandidateWorkPage>> listWork(
    WorkspaceTicket ticket, WorkCandidatePartition partition, CandidateWorkListRequest request,
  );

  /// Null detail means exact absence (or no such retained revision), only
  /// after admission and integrity validation. Absence has a snapshot token.
  /// Historical detail has no edit receipt.
  Future<Result<CandidateWorkDetailRead>> readWork(
    WorkspaceTicket ticket, CandidateWorkId id, {CandidateWorkRevisionId? revision},
  );

  /// Recheck synchronously before publication; not a trusted lease.
  CandidateWorkProjectionStatus projectionStatus(
    WorkspaceTicket ticket, WorkCandidatePartition partition, CandidateWorkProjectionToken token,
  );

  /// Explicit exact-candidate inspection; never replays the mutation.
  Future<Result<CandidateWorkRecoveryOutcome>> reconcileCommit(
    WorkspaceTicket ticket, CandidateWorkRevisionId candidate,
  );

  /// Confirm exact current persisted revision and return metadata only.
  Future<Result<CandidateWorkReceipt?>> readReceipt(
    WorkspaceTicket ticket, CandidateWorkId id,
  );

  Future<Result<CandidateWorkCommitOutcome>> createDraft(
    WorkspaceTicket ticket, CreateCandidateWork request,
  );

  /// Future owner must reconstruct and validate internally supplied evidence.
  /// Caller cannot supply evidence values through this interface.
  Future<Result<CandidateWorkCommitOutcome>> changeDraft(
    WorkspaceTicket ticket, EditCandidateWork change,
    {required CandidateWorkReadToken? receipt},
  );

  /// Owner stages the closed fixture selection itself after exact receipt
  /// admission; caller cannot submit a staged candidate as a commit.
  Future<Result<CandidateWorkCommitOutcome>> captureEvidence(
    WorkspaceTicket ticket, CaptureCandidateWorkEvidence command,
    {required CandidateWorkReadToken? receipt},
  );

  Future<Result<CandidateWorkCommitOutcome>> completeLocally(
    WorkspaceTicket ticket, CompleteCandidateWork change,
    {required CandidateWorkReadToken? receipt},
  );
}
