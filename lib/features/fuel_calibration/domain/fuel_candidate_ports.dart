import '../../../core/domain/result/result.dart';
import '../../../core/storage/domain/workspace_admission.dart';
import 'fuel_candidate_snapshot.dart';
import 'fuel_candidate_draft.dart';

/// Internal fabricated stage only; return does not grant authority.
abstract interface class SyntheticFuelSnapshotSource {
  Future<Result<FuelCandidateSnapshot>> stage(FuelSnapshotIdentity identity);
}

final class FuelSnapshotPublicationRequest {
  FuelSnapshotPublicationRequest({required this.next, required this.expectedPrevious}) {
    final previous = expectedPrevious;
    if (previous != null && (previous.target != next.target || previous == next)) {
      throw ArgumentError('Invalid fuel snapshot publication precondition.');
    }
  }
  final FuelSnapshotIdentity next;
  final FuelSnapshotIdentity? expectedPrevious;
}

enum FuelSnapshotPublicationOutcome {
  denied, busy, previousMismatch, committedCurrent, committedHidden, requiresReview,
}

/// Owner must stage internally; no arbitrary prebuilt snapshot input.
abstract interface class SyntheticFuelSnapshotPublicationOwner {
  Future<Result<FuelSnapshotPublicationOutcome>> refreshAndPublish(
    WorkspaceTicket ticket, FuelSnapshotPublicationRequest request,
  );
}

/// Owner must independently verify that original is pinned, admitted and
/// fresh, and atomically enforce absence of another nonterminal draft.
final class FuelDraftCreationRequest {
  FuelDraftCreationRequest({required this.original, required this.initial}) {
    if (initial.draft.target != original.target) {
      throw ArgumentError('Invalid fuel draft creation target.');
    }
  }
  final FuelSnapshotIdentity original;
  final FuelRevisionIdentity initial;
}

enum FuelDraftCommitOutcome {
  denied, busy, staleRevision, invalidIntent, alreadyExists,
  committedCurrent, committedHidden, requiresReview,
}

/// Untrusted caller-facing handle types. Concrete owner compares reference
/// identity, not caller-implemented fields or equal IDs.
abstract interface class FuelSnapshotReadToken {}
abstract interface class FuelDraftReadToken {}

/// Same serialized owner, local CAS/reconstruction and exact read handles.
/// No server mutation or dispatch.
abstract interface class SyntheticFuelDraftOwner {
  Future<Result<FuelDraftCommitOutcome>> createDraft(
    WorkspaceTicket ticket, FuelDraftCreationRequest request,
    {required FuelSnapshotReadToken? receipt}
  );
  Future<Result<FuelDraftCommitOutcome>> changeDraft(
    WorkspaceTicket ticket, FuelRevisionStep step,
    {required FuelDraftReadToken? receipt}
  );
}
