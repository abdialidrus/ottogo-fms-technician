import '../../domain/result/result.dart';
import 'store_lifecycle_models.dart';
import 'store_lifecycle_ports.dart';

/// Isolated lifecycle rehearsal. No operational DI, file opener or keychain
/// adapter. Input is an already selected opaque ID, NOT account authorization.
/// One instance admits one operation at a time; cross-process ownership and
/// account binding are prerequisites of later milestones.
final class ClosedStoreLifecycle {
  ClosedStoreLifecycle({
    required StoreCatalog catalog,
    required StoreKeyVault vault,
    required StoreSecretSource secrets,
    required ClosedStoreBoundary boundary,
  }) : _catalog = catalog, _vault = vault, _secrets = secrets,
       _boundary = boundary;

  final StoreCatalog _catalog;
  final StoreKeyVault _vault;
  final StoreSecretSource _secrets;
  final ClosedStoreBoundary _boundary;
  bool _busy = false;

  Future<StoreCheck> provisionNew(StoreId id) =>
      _exclusive(() => _provision(id));

  /// This is existing-store verification only, not an operational open.
  Future<StoreCheck> verifyExisting(StoreId id) =>
      _exclusive(() => _verifyExisting(id));

  Future<StoreCheck> _exclusive(Future<StoreCheck> Function() run) async {
    if (_busy) return const StoreBlocked(StoreBlock.busy);
    _busy = true;
    try {
      return await run();
    } on Object {
      // Never surface raw platform/SQL errors or secret-bearing diagnostics.
      return const StoreBlocked(StoreBlock.boundaryUnavailable);
    } finally {
      _busy = false;
    }
  }

  Future<StoreCheck> _provision(StoreId id) async {
    final lookup = await _catalog.read(id);
    if (lookup is! Ok<StoreRecord?>) return _unavailable;
    final existing = lookup.value;
    if (existing != null) {
      if (existing.id != id) return _mismatch;
      return StoreBlocked(existing.phase == CatalogPhase.provisioning
          ? StoreBlock.interruptedProvisioning : StoreBlock.alreadyReserved);
    }
    final artifact = await _boundary.inspect(id);
    if (artifact is! Ok<StoreArtifact>) return _unavailable;
    if (artifact.value != StoreArtifact.absent) return _artifactConflict;
    final prior = await _vault.read(id);
    switch (prior.availability) {
      case KeyAvailability.missing:
        break;
      case KeyAvailability.present:
        return _artifactConflict;
      case KeyAvailability.locked:
        return const StoreBlocked(StoreBlock.keyLocked);
      case KeyAvailability.unavailable:
        return const StoreBlocked(StoreBlock.keyUnavailable);
    }
    if (await _catalog.reserve(id) is! Ok<void>) return _unavailable;
    final reserved = await _catalog.read(id);
    if (reserved is! Ok<StoreRecord?>) return _unavailable;
    if (!_matches(reserved.value, id, CatalogPhase.provisioning)) {
      return _mismatch;
    }
    // The durable marker precedes key generation, key write and DB creation.
    // Any failed/ambiguous subsequent step preserves all artifacts and marker.
    final secret = _secrets.generate();
    if (await _vault.createIfAbsent(id, secret) is! Ok<void>) {
      return _unavailable;
    }
    final readback = await _vault.read(id);
    final block = _keyBlock(readback);
    if (block != null) return block;
    if (!secret.matches(readback.secret!)) {
      return const StoreBlocked(StoreBlock.keyReadbackMismatch);
    }
    if (await _boundary.createAndVerifyClosed(id, secret) is! Ok<void>) {
      return _verificationFailed;
    }
    if (await _catalog.markVerified(id) is! Ok<void>) return _unavailable;
    final ready = await _catalog.read(id);
    if (ready is! Ok<StoreRecord?>) return _unavailable;
    return _matches(ready.value, id, CatalogPhase.verifiedClosed)
        ? const StoreVerifiedClosed() : _mismatch;
  }

  Future<StoreCheck> _verifyExisting(StoreId id) async {
    final lookup = await _catalog.read(id);
    if (lookup is! Ok<StoreRecord?>) return _unavailable;
    final record = lookup.value;
    if (record == null) return const StoreBlocked(StoreBlock.missingCatalog);
    if (record.id != id) return _mismatch;
    if (record.phase != CatalogPhase.verifiedClosed) {
      return const StoreBlocked(StoreBlock.interruptedProvisioning);
    }
    final artifact = await _boundary.inspect(id);
    if (artifact is! Ok<StoreArtifact>) return _unavailable;
    switch (artifact.value) {
      case StoreArtifact.absent:
        return const StoreBlocked(StoreBlock.missingArtifact);
      case StoreArtifact.unsafeOrAmbiguous:
        return _artifactConflict;
      case StoreArtifact.existingCandidate:
        break;
    }
    final observed = await _vault.read(id);
    final block = _keyBlock(observed);
    if (block != null) return block;
    if (await _boundary.verifyExistingClosed(id, observed.secret!)
        is! Ok<void>) {
      return _verificationFailed;
    }
    final ready = await _catalog.read(id);
    if (ready is! Ok<StoreRecord?>) return _unavailable;
    return _matches(ready.value, id, CatalogPhase.verifiedClosed)
        ? const StoreVerifiedClosed() : _mismatch;
  }

  static bool _matches(StoreRecord? record, StoreId id, CatalogPhase phase) =>
      record != null && record.id == id && record.phase == phase;

  static StoreBlocked? _keyBlock(KeyObservation observed) =>
      switch (observed.availability) {
        KeyAvailability.present => null,
        KeyAvailability.missing => const StoreBlocked(StoreBlock.missingKey),
        KeyAvailability.locked => const StoreBlocked(StoreBlock.keyLocked),
        KeyAvailability.unavailable =>
          const StoreBlocked(StoreBlock.keyUnavailable),
      };

  static const _unavailable = StoreBlocked(StoreBlock.boundaryUnavailable);
  static const _mismatch = StoreBlocked(StoreBlock.catalogMismatch);
  static const _artifactConflict = StoreBlocked(StoreBlock.artifactConflict);
  static const _verificationFailed = StoreBlocked(StoreBlock.verificationFailed);
}
