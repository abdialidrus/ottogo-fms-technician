import '../../../core/domain/result/result.dart';
import '../../../core/storage/domain/workspace_admission.dart';
import 'inventory_candidate_generation.dart';

/// Internal fabricated staging boundary only. A stage result is not an
/// authorization, publication receipt or server snapshot.
abstract interface class SyntheticInventoryStageSource {
  Future<Result<InventoryCandidateGeneration>> stage(InventoryGenerationIdentity identity);
}

enum InventoryPublicationOutcome {
  denied,
  busy,
  previousMismatch,
  committedCurrent,
  committedHidden,
  requiresReview,
}

/// Exact CAS precondition, bound to partition AND kind. Null means no prior
/// active generation, not unknown. Actual nonreuse requires storage checks.
final class InventoryPublicationRequest {
  InventoryPublicationRequest({
    required this.next, required this.expectedPrevious,
  }) {
    final previous = expectedPrevious;
    if (previous != null &&
        (previous.partition != next.partition || previous.kind != next.kind ||
         previous == next)) {
      throw ArgumentError('Invalid inventory fixture publication precondition.');
    }
  }

  final InventoryGenerationIdentity next;
  final InventoryGenerationIdentity? expectedPrevious;
}

/// Future isolated owner stages internally; never accepts an arbitrary
/// prebuilt generation for publication. No real store implementation in B.
abstract interface class SyntheticInventoryPublicationOwner {
  Future<Result<InventoryPublicationOutcome>> refreshAndPublish(
    WorkspaceTicket ticket, InventoryPublicationRequest request,
  );
}

/// Internal read/reconstruction contract, not a UI or public projection API.
/// Implementation must pin a generation inside its owner transaction.
/// Ok(null) means confirmed absence; denial/corruption is typed failure.
/// F adds separately guarded freshness and owner-bound projection receipts.
abstract interface class SyntheticInventoryGenerationReader {
  Future<Result<InventoryCandidateGeneration?>> readActive(
    InventoryCandidatePartition partition, InventoryGenerationKind kind,
  );
}
