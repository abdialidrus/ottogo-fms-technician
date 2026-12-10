import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/storage/domain/account_binding.dart';
import 'package:ottogo_fms_technician/core/storage/domain/bound_store_lifecycle.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_models.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_ports.dart';

AccountStoreIdentity _owner(String id) => AccountStoreIdentity(
  environment: StorageEnvironment.development,
  apiBase: Uri.parse('https://bound-fixture.example.invalid/api/'),
  accountId: id,
);

final class _Ids implements StoreIdSource {
  int calls = 0;
  @override
  StoreId generate() {
    calls++;
    return StoreId('1' * 32);
  }
}

final class _Fixture implements BoundStoreCatalog, StoreKeyVault,
    StoreSecretSource, BoundClosedStoreBoundary {
  final ids = _Ids();
  final events = <String>[];
  BoundStoreRecord? record;
  StoreSecret? key;
  StoreArtifact artifact = StoreArtifact.absent;
  bool ambiguousReserve = false;
  bool wrongSentinel = false;
  bool wrongReverse = false;

  BoundStoreLifecycle lifecycle() => BoundStoreLifecycle(
    catalog: this, vault: this, ids: ids, secrets: this, boundary: this,
    formatVersion: 1, schemaVersion: 1,
  );

  @override
  Future<Result<BoundStoreRecord?>> byOwner(AccountStoreIdentity owner) async =>
      Result.ok(record?.binding.owner == owner ? record : null);

  @override
  Future<Result<BoundStoreRecord?>> byId(StoreId id) async =>
      Result.ok(!wrongReverse && record?.binding.storeId == id ? record : null);

  @override
  Future<Result<void>> reserve(AccountStoreBinding binding) async {
    events.add('reserve');
    if (record != null) return const Result.error(ConflictFailure());
    record = BoundStoreRecord(binding, CatalogPhase.provisioning);
    return ambiguousReserve ? const Result.error(StorageFailure()) : const Result.ok(null);
  }

  @override
  Future<Result<void>> markVerified(AccountStoreBinding binding) async {
    events.add('mark');
    if (record != BoundStoreRecord(binding, CatalogPhase.provisioning)) {
      return const Result.error(ConflictFailure());
    }
    record = BoundStoreRecord(binding, CatalogPhase.verifiedClosed);
    return const Result.ok(null);
  }

  @override
  StoreSecret generate() {
    events.add('generate');
    return StoreSecret('a' * 64);
  }

  @override
  Future<KeyObservation> read(StoreId id) async => key == null
      ? const KeyObservation.missing() : KeyObservation.present(key!);

  @override
  Future<Result<void>> createIfAbsent(StoreId id, StoreSecret secret) async {
    events.add('key');
    if (key != null || record?.phase != CatalogPhase.provisioning) {
      return const Result.error(ConflictFailure());
    }
    key = secret;
    return const Result.ok(null);
  }

  @override
  Future<Result<StoreArtifact>> inspect(StoreId id) async => Result.ok(artifact);

  StoreSentinel _sentinel(AccountStoreBinding binding) => StoreSentinel(
    binding: wrongSentinel
        ? AccountStoreBinding(owner: _owner('foreign'), storeId: binding.storeId)
        : binding,
    formatVersion: 1, schemaVersion: 1,
  );

  @override
  Future<Result<StoreSentinel>> createAndVerifyClosed(
    AccountStoreBinding binding, StoreSecret secret,
  ) async {
    events.add('create');
    artifact = StoreArtifact.existingCandidate;
    return Result.ok(_sentinel(binding));
  }

  @override
  Future<Result<StoreSentinel>> verifyExistingClosed(
    AccountStoreBinding binding, StoreSecret secret,
  ) async {
    events.add('verify');
    return Result.ok(_sentinel(binding));
  }
}

Matcher _blocked(StoreBlock reason) =>
    isA<StoreBlocked>().having((value) => value.reason, 'reason', reason);

void main() {
  test('binding reservation precedes key and exact sentinel verification', () async {
    final f = _Fixture();
    final owner = _owner('a');
    expect(await f.lifecycle().provisionNew(owner), isA<StoreVerifiedClosed>());
    expect(f.events, ['reserve', 'generate', 'key', 'create', 'mark']);
    expect(f.record?.binding.owner, owner);
    expect(f.record?.phase, CatalogPhase.verifiedClosed);
    f.events.clear();
    expect(await f.lifecycle().verifyExisting(owner), isA<StoreVerifiedClosed>());
    expect(f.events, ['verify']);
    expect(f.ids.calls, 1);
    expect(await f.lifecycle().provisionNew(_owner('b')),
      _blocked(StoreBlock.catalogMismatch));
    expect(f.events, ['verify']);
  });

  test('ambiguous reservation is preserved and never creates key or database', () async {
    final f = _Fixture()..ambiguousReserve = true;
    final owner = _owner('a');
    expect(await f.lifecycle().provisionNew(owner),
      _blocked(StoreBlock.boundaryUnavailable));
    expect(f.events, ['reserve']);
    expect(f.record?.phase, CatalogPhase.provisioning);
    expect(await f.lifecycle().provisionNew(owner),
      _blocked(StoreBlock.interruptedProvisioning));
    expect(await f.lifecycle().verifyExisting(owner),
      _blocked(StoreBlock.interruptedProvisioning));
    expect(f.events, ['reserve']);
    expect(f.key, isNull);
    expect(f.artifact, StoreArtifact.absent);
  });

  test('foreign sentinel preserves provisioning marker and blocks recovery', () async {
    final f = _Fixture()..wrongSentinel = true;
    final owner = _owner('a');
    expect(await f.lifecycle().provisionNew(owner),
      _blocked(StoreBlock.verificationFailed));
    expect(f.record?.phase, CatalogPhase.provisioning);
    expect(f.events, ['reserve', 'generate', 'key', 'create']);
    expect(await f.lifecycle().verifyExisting(owner),
      _blocked(StoreBlock.interruptedProvisioning));
    expect(f.key, isNotNull);
    expect(f.artifact, StoreArtifact.existingCandidate);
  });

  test('existing verification never allocates or repairs missing binding or key', () async {
    final f = _Fixture();
    final owner = _owner('a');
    expect(await f.lifecycle().verifyExisting(owner), _blocked(StoreBlock.missingCatalog));
    expect(f.ids.calls, 0);
    expect(f.events, isEmpty);
    expect(await f.lifecycle().provisionNew(owner), isA<StoreVerifiedClosed>());
    f.events.clear();
    f.wrongReverse = true;
    expect(await f.lifecycle().verifyExisting(owner), _blocked(StoreBlock.catalogMismatch));
    f.wrongReverse = false;
    f.key = null;
    expect(await f.lifecycle().verifyExisting(owner), _blocked(StoreBlock.missingKey));
    expect(f.events, isEmpty);
    expect(f.ids.calls, 1);
  });
}
