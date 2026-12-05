import '../../domain/result/result.dart';
import 'store_lifecycle_models.dart';

/// Adapter must durably reserve only absent records (atomic compare/create).
/// markVerified is compare-and-set from provisioning, never an upsert.
/// An ambiguous write must fail; subsequent operations must re-read state.
abstract interface class StoreCatalog {
  Future<Result<StoreRecord?>> read(StoreId id);
  Future<Result<void>> reserve(StoreId id);
  Future<Result<void>> markVerified(StoreId id);
}

/// Adapter must never overwrite, reset, migrate or delete an existing key.
/// Null must not be used to represent platform errors; report unavailable
/// when missing versus locked cannot be distinguished reliably.
abstract interface class StoreKeyVault {
  Future<KeyObservation> read(StoreId id);
  Future<Result<void>> createIfAbsent(StoreId id, StoreSecret secret);
}

abstract interface class StoreSecretSource {
  StoreSecret generate();
}

/// Caller must hold exclusive filesystem ownership; adapter must enforce
/// private directory, path/sidecar safety, no-create read-only verification,
/// cipher, identity sentinel and close on every path. No real adapter yet.
abstract interface class ClosedStoreBoundary {
  Future<Result<StoreArtifact>> inspect(StoreId id);
  /// Exclusively creates a new encrypted fixture; never replaces an artifact.
  /// Must verify close/reopen independently before returning success.
  Future<Result<void>> createAndVerifyClosed(StoreId id, StoreSecret secret);
  /// No mutation, no migration and no surviving connection.
  Future<Result<void>> verifyExistingClosed(StoreId id, StoreSecret secret);
}
