import '../../../core/domain/result/result.dart';
import 'master_bundle.dart';

/// Synthetic-only source contract. Must independently validate each page,
/// scope and observation; no real transport or implementation in B.
abstract interface class SyntheticMasterBundleSource {
  Future<Result<MasterBundle>> stage(MasterBundleIdentity identity);
}

/// Outcome is about the candidate local transaction, not server state,
/// permission or permission to publish a retained projection.
enum MasterBundlePublicationOutcome {
  denied,
  busy,
  previousMismatch,
  committedCurrent,
  committedHidden,
  requiresReview,
}

/// Isolated synthetic store contract. Future adapter owns admission, exact
/// scoped query, all-or-nothing transaction and immediate publication check.
/// No real database, token, generic write API or delete/clear/retry path.
abstract interface class SyntheticMasterBundleStore {
  /// Ok(null) means no pointer, not an empty observed dataset. Any corrupt,
  /// inaccessible or ambiguous pointer/payload must return typed failure.
  Future<Result<MasterBundle?>> readActive(MasterBundlePartition partition);

  /// Compare exact prior identity under the same partition (null = absent).
  /// Never overwrite a generation. A confirmed commit may become hidden on
  /// revocation; uncertain outcome requires review, not automatic replay.
  Future<MasterBundlePublicationOutcome> publish(
    MasterBundle bundle, {
    required MasterBundleIdentity? expectedPrevious,
  });
}
