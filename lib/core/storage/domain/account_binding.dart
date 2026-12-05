import '../../domain/failure/failure.dart';
import '../../domain/result/result.dart';
import 'storage_identity.dart';
import 'store_lifecycle_models.dart';

abstract interface class StoreIdSource {
  StoreId generate();
}

/// Persistent catalog must enforce unique owner and unique opaque ID in one
/// atomic reservation with the provisioning marker. No overwrite or reuse.
/// Existing lookups do not allocate IDs. No adapter implemented.
abstract interface class AccountBindingCatalog {
  Future<Result<AccountStoreBinding?>> byOwner(AccountStoreIdentity owner);
  Future<Result<AccountStoreBinding?>> byId(StoreId id);
}

/// Closed, read-only verifier must check catalog identity, key/cipher and
/// actual encrypted sentinel on the same exclusively owned connection, then
/// close on every path. No create, migration or returned database handle.
abstract interface class BoundSentinelReader {
  Future<Result<StoreSentinel>> verifyClosed(AccountStoreBinding expected);
}

/// Read-only rehearsal. Never allocates a missing account store. A matching
/// sentinel is not permission, an offline lease or native encryption proof.
final class BoundStoreVerifier {
  const BoundStoreVerifier(this._catalog, this._reader);
  final AccountBindingCatalog _catalog;
  final BoundSentinelReader _reader;

  Future<Result<AccountStoreBinding>> verify(
    AccountStoreIdentity owner, {
    required int formatVersion,
    required int schemaVersion,
  }) async {
    if (formatVersion <= 0 || schemaVersion <= 0) {
      return const Result.error(InvalidOperationFailure());
    }
    try {
      final found = await _catalog.byOwner(owner);
      if (found is! Ok<AccountStoreBinding?>) return _blocked;
      final binding = found.value;
      if (binding == null) return const Result.error(NotFoundFailure());
      if (binding.owner != owner || !await _agrees(binding)) return _blocked;
      final observed = await _reader.verifyClosed(binding);
      if (observed is! Ok<StoreSentinel> ||
          !observed.value.matches(binding, formatVersion: formatVersion,
              schemaVersion: schemaVersion)) return _blocked;
      if (!await _agrees(binding)) return _blocked;
      final again = await _catalog.byOwner(owner);
      if (again is! Ok<AccountStoreBinding?> || again.value != binding) {
        return _blocked;
      }
      return Result.ok(binding);
    } on Object {
      return _blocked;
    }
  }

  Future<bool> _agrees(AccountStoreBinding binding) async {
    final reverse = await _catalog.byId(binding.storeId);
    return reverse is Ok<AccountStoreBinding?> && reverse.value == binding;
  }

  static const _blocked = Result<AccountStoreBinding>.error(SecurityFailure());
}
