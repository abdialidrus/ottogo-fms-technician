import '../../domain/result/result.dart';
import 'account_binding.dart';
import 'storage_identity.dart';
import 'store_lifecycle_models.dart';
import 'store_lifecycle_ports.dart';

/// Both lookup directions return this same immutable catalog record.
final class BoundStoreRecord {
  const BoundStoreRecord(this.binding, this.phase);

  final AccountStoreBinding binding;
  final CatalogPhase phase;

  @override
  bool operator ==(Object other) =>
      other is BoundStoreRecord &&
      other.binding == binding &&
      other.phase == phase;

  @override
  int get hashCode => Object.hash(binding, phase);

  @override
  String toString() => 'BoundStoreRecord(${phase.name}, redacted)';
}

/// The future persistent implementation must use a single transaction to
/// reserve the exact owner and store ID with a provisioning marker. Both
/// unique constraints are mandatory; separate writes to legacy catalogs
/// cannot implement this interface safely. No overwrite, delete or reuse.
/// Errors including ambiguous commits must not be retried blindly.
abstract interface class BoundStoreCatalog {
  Future<Result<BoundStoreRecord?>> byOwner(AccountStoreIdentity owner);
  Future<Result<BoundStoreRecord?>> byId(StoreId id);

  /// Insert only if BOTH owner and ID are absent, durably and atomically.
  Future<Result<void>> reserve(AccountStoreBinding binding);

  /// CAS only from the exact binding in provisioning phase.
  Future<Result<void>> markVerified(AccountStoreBinding binding);
}

/// Future encrypted native adapter. Must hold exclusive private path and
/// sidecar ownership, prove actual cipher/key, read exact sentinel on the
/// same verified connection, and close before returning. Creation must
/// close and independently reopen for verification; existing verification
/// must not create, migrate or mutate any artifact. Never expose handles.
abstract interface class BoundClosedStoreBoundary {
  Future<Result<StoreArtifact>> inspect(StoreId id);
  Future<Result<StoreSentinel>> createAndVerifyClosed(
    AccountStoreBinding binding,
    StoreSecret secret,
  );
  Future<Result<StoreSentinel>> verifyExistingClosed(
    AccountStoreBinding binding,
    StoreSecret secret,
  );
}

/// Source-only orchestration for the unified catalog contract. Not a
/// session, authorization grant, native opener, or operational registration.
/// The future owner MUST establish exclusive catalog/vault/filesystem
/// ownership across processes for the complete call, not just this instance.
/// No concrete persistent catalog or native boundary is registered here.
final class BoundStoreLifecycle {
  BoundStoreLifecycle({
    required BoundStoreCatalog catalog,
    required StoreKeyVault vault,
    required StoreIdSource ids,
    required StoreSecretSource secrets,
    required BoundClosedStoreBoundary boundary,
    required int formatVersion,
    required int schemaVersion,
  }) : _catalog = catalog,
       _vault = vault,
       _ids = ids,
       _secrets = secrets,
       _boundary = boundary,
       _formatVersion = formatVersion,
       _schemaVersion = schemaVersion {
    if (formatVersion <= 0 || schemaVersion <= 0) {
      throw ArgumentError('Invalid store version.');
    }
  }

  final BoundStoreCatalog _catalog;
  final StoreKeyVault _vault;
  final StoreIdSource _ids;
  final StoreSecretSource _secrets;
  final BoundClosedStoreBoundary _boundary;
  final int _formatVersion;
  final int _schemaVersion;
  bool _busy = false;

  Future<StoreCheck> provisionNew(AccountStoreIdentity owner) =>
      _exclusive(() => _provision(owner));

  /// Never allocate an ID/key or create a file for a missing account.
  Future<StoreCheck> verifyExisting(AccountStoreIdentity owner) =>
      _exclusive(() => _verifyExisting(owner));

  Future<StoreCheck> _exclusive(Future<StoreCheck> Function() run) async {
    if (_busy) return const StoreBlocked(StoreBlock.busy);
    _busy = true;
    try {
      return await run();
    } on Object {
      // Platform boundaries may include secret-bearing SQL or paths.
      return _unavailable;
    } finally {
      _busy = false;
    }
  }

  Future<StoreCheck> _provision(AccountStoreIdentity owner) async {
    final found = await _catalog.byOwner(owner);
    if (found is! Ok<BoundStoreRecord?>) return _unavailable;
    final existing = found.value;
    if (existing != null) {
      if (existing.binding.owner != owner) return _mismatch;
      final blocked = await _checkCatalog(existing);
      if (blocked != null) return blocked;
      return StoreBlocked(existing.phase == CatalogPhase.provisioning
          ? StoreBlock.interruptedProvisioning
          : StoreBlock.alreadyReserved);
    }
    final binding = AccountStoreBinding(owner: owner, storeId: _ids.generate());
    final reverse = await _catalog.byId(binding.storeId);
    if (reverse is! Ok<BoundStoreRecord?>) return _unavailable;
    if (reverse.value != null) return _mismatch;

    final prior = await _requireAbsentArtifacts(binding.storeId);
    if (prior != null) return prior;
    if (await _catalog.reserve(binding) is! Ok<void>) return _unavailable;

    final reserved = BoundStoreRecord(binding, CatalogPhase.provisioning);
    final reservationCheck = await _checkCatalog(reserved);
    if (reservationCheck != null) return reservationCheck;
    // Recheck absence after reservation. Failure preserves the marker.
    final afterReservation = await _requireAbsentArtifacts(binding.storeId);
    if (afterReservation != null) return afterReservation;

    final secret = _secrets.generate();
    if (await _vault.createIfAbsent(binding.storeId, secret) is! Ok<void>) {
      return _unavailable;
    }
    final observed = await _vault.read(binding.storeId);
    final keyBlock = _keyBlock(observed);
    if (keyBlock != null) return keyBlock;
    if (!secret.matches(observed.secret!)) {
      return const StoreBlocked(StoreBlock.keyReadbackMismatch);
    }
    final beforeCreate = await _checkCatalog(reserved);
    if (beforeCreate != null) return beforeCreate;
    final sentinel = await _boundary.createAndVerifyClosed(binding, secret);
    if (!_matchesSentinel(sentinel, binding)) return _verificationFailed;
    final beforeMark = await _checkCatalog(reserved);
    if (beforeMark != null) return beforeMark;
    if (await _catalog.markVerified(binding) is! Ok<void>) return _unavailable;
    final ready = await _checkCatalog(
      BoundStoreRecord(binding, CatalogPhase.verifiedClosed),
    );
    return ready ?? const StoreVerifiedClosed();
  }

  Future<StoreCheck> _verifyExisting(AccountStoreIdentity owner) async {
    final found = await _catalog.byOwner(owner);
    if (found is! Ok<BoundStoreRecord?>) return _unavailable;
    final record = found.value;
    if (record == null) return const StoreBlocked(StoreBlock.missingCatalog);
    final binding = record.binding;
    if (binding.owner != owner) return _mismatch;
    final initial = await _checkCatalog(record);
    if (initial != null) return initial;
    if (record.phase != CatalogPhase.verifiedClosed) {
      return const StoreBlocked(StoreBlock.interruptedProvisioning);
    }
    final artifact = await _boundary.inspect(binding.storeId);
    if (artifact is! Ok<StoreArtifact>) return _unavailable;
    switch (artifact.value) {
      case StoreArtifact.absent:
        return const StoreBlocked(StoreBlock.missingArtifact);
      case StoreArtifact.unsafeOrAmbiguous:
        return _artifactConflict;
      case StoreArtifact.existingCandidate:
        break;
    }
    final observed = await _vault.read(binding.storeId);
    final keyBlock = _keyBlock(observed);
    if (keyBlock != null) return keyBlock;
    final beforeVerify = await _checkCatalog(record);
    if (beforeVerify != null) return beforeVerify;
    final sentinel = await _boundary.verifyExistingClosed(binding, observed.secret!);
    if (!_matchesSentinel(sentinel, binding)) return _verificationFailed;
    final finalCheck = await _checkCatalog(record);
    return finalCheck ?? const StoreVerifiedClosed();
  }

  Future<StoreBlocked?> _checkCatalog(BoundStoreRecord expected) async {
    final forward = await _catalog.byOwner(expected.binding.owner);
    if (forward is! Ok<BoundStoreRecord?>) return _unavailable;
    if (forward.value != expected) return _mismatch;
    final reverse = await _catalog.byId(expected.binding.storeId);
    if (reverse is! Ok<BoundStoreRecord?>) return _unavailable;
    return reverse.value == expected ? null : _mismatch;
  }

  Future<StoreBlocked?> _requireAbsentArtifacts(StoreId id) async {
    final artifact = await _boundary.inspect(id);
    if (artifact is! Ok<StoreArtifact>) return _unavailable;
    if (artifact.value != StoreArtifact.absent) return _artifactConflict;
    final key = await _vault.read(id);
    return switch (key.availability) {
      KeyAvailability.missing => null,
      KeyAvailability.present => _artifactConflict,
      KeyAvailability.locked => const StoreBlocked(StoreBlock.keyLocked),
      KeyAvailability.unavailable => const StoreBlocked(StoreBlock.keyUnavailable),
    };
  }

  bool _matchesSentinel(
    Result<StoreSentinel> result,
    AccountStoreBinding expected,
  ) => result is Ok<StoreSentinel> && result.value.matches(
    expected, formatVersion: _formatVersion, schemaVersion: _schemaVersion,
  );

  static StoreBlocked? _keyBlock(KeyObservation observed) =>
      switch (observed.availability) {
        KeyAvailability.present => null,
        KeyAvailability.missing => const StoreBlocked(StoreBlock.missingKey),
        KeyAvailability.locked => const StoreBlocked(StoreBlock.keyLocked),
        KeyAvailability.unavailable => const StoreBlocked(StoreBlock.keyUnavailable),
      };

  static const _unavailable = StoreBlocked(StoreBlock.boundaryUnavailable);
  static const _mismatch = StoreBlocked(StoreBlock.catalogMismatch);
  static const _artifactConflict = StoreBlocked(StoreBlock.artifactConflict);
  static const _verificationFailed = StoreBlocked(StoreBlock.verificationFailed);
}
