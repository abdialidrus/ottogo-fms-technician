import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/storage/data/secure_store_secret_source.dart';
import 'package:ottogo_fms_technician/core/storage/domain/closed_store_lifecycle.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_models.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_ports.dart';

final class _Fixture implements StoreCatalog,
    StoreSecretSource, ClosedStoreBoundary {
  final id = StoreId('1' * 32);
  final events = <String>[];
  StoreRecord? record;
  StoreSecret? key;
  StoreArtifact artifact = StoreArtifact.absent;
  KeyAvailability? readOverride;
  bool failCreate = false;
  bool failWrite = false;
  bool failMark = false;
  bool wrongReadback = false;
  bool failVerify = false;
  Completer<void>? inspectGate;

  late final lifecycle = ClosedStoreLifecycle(
    catalog: this, vault: _Vault(this), secrets: this, boundary: this,
  );

  @override
  Future<Result<StoreRecord?>> read(StoreId id) async {
    events.add('catalog.read');
    return Result.ok(record);
  }

  @override
  Future<Result<void>> reserve(StoreId id) async {
    events.add('catalog.reserve');
    if (record != null) return const Result.error(ConflictFailure());
    record = StoreRecord(id, CatalogPhase.provisioning);
    return const Result.ok(null);
  }

  @override
  Future<Result<void>> markVerified(StoreId id) async {
    events.add('catalog.markVerified');
    if (failMark || record?.phase != CatalogPhase.provisioning ||
        record?.id != id) return const Result.error(StorageFailure());
    record = StoreRecord(id, CatalogPhase.verifiedClosed);
    return const Result.ok(null);
  }

  @override
  StoreSecret generate() {
    events.add('secret.generate');
    return StoreSecret('a' * 64);
  }

  @override
  Future<Result<StoreArtifact>> inspect(StoreId id) async {
    events.add('artifact.inspect');
    await inspectGate?.future;
    return Result.ok(artifact);
  }

  @override
  Future<Result<void>> createAndVerifyClosed(
    StoreId id, StoreSecret secret,
  ) async {
    events.add('artifact.createAndVerify');
    if (artifact != StoreArtifact.absent) {
      return const Result.error(ConflictFailure());
    }
    artifact = StoreArtifact.existingCandidate;
    return failCreate ? const Result.error(StorageFailure())
        : const Result.ok(null);
  }

  @override
  Future<Result<void>> verifyExistingClosed(
    StoreId id, StoreSecret secret,
  ) async {
    events.add('artifact.verifyExisting');
    return failVerify ? const Result.error(SecurityFailure())
        : const Result.ok(null);
  }

  void seedReady() {
    record = StoreRecord(id, CatalogPhase.verifiedClosed);
    artifact = StoreArtifact.existingCandidate;
    key = StoreSecret('a' * 64);
  }
}

final class _Vault implements StoreKeyVault {
  _Vault(this.f);
  final _Fixture f;

  @override
  Future<KeyObservation> read(StoreId id) async {
    f.events.add('vault.read');
    return switch (f.readOverride) {
      KeyAvailability.locked => const KeyObservation.locked(),
      KeyAvailability.unavailable => const KeyObservation.unavailable(),
      KeyAvailability.missing => const KeyObservation.missing(),
      _ => f.key == null ? const KeyObservation.missing()
        : KeyObservation.present(f.wrongReadback
            ? StoreSecret('b' * 64) : f.key!),
    };
  }

  @override
  Future<Result<void>> createIfAbsent(StoreId id, StoreSecret secret) async {
    f.events.add('vault.create');
    if (f.key != null) return const Result.error(ConflictFailure());
    f.key = secret; // Simulate an ambiguous error after the write.
    return f.failWrite ? const Result.error(StorageFailure())
        : const Result.ok(null);
  }
}

Matcher blocked(StoreBlock reason) =>
    isA<StoreBlocked>().having((b) => b.reason, 'reason', reason);

void main() {
  test('secret generation uses valid encoding and redacted diagnostics', () {
    final source = SecureStoreSecretSource();
    final secret = source.generate();
    expect(secret.forStorageBoundary, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(secret.toString(), 'StoreSecret(redacted)');
    expect(KeyObservation.present(secret).toString(),
        'KeyObservation(present)');
    expect(() => StoreSecret('bad'), throwsArgumentError);
    expect(() => StoreId('../database'), throwsArgumentError);
  });

  test('reservation and readback precede encrypted fixture creation', () async {
    final f = _Fixture();
    expect(await f.lifecycle.provisionNew(f.id), isA<StoreVerifiedClosed>());
    expect(f.events, [
      'catalog.read', 'artifact.inspect', 'vault.read', 'catalog.reserve',
      'catalog.read', 'secret.generate', 'vault.create', 'vault.read',
      'artifact.createAndVerify', 'catalog.markVerified', 'catalog.read',
    ]);
    expect(f.record?.phase, CatalogPhase.verifiedClosed);
    f.events.clear();
    expect(await f.lifecycle.verifyExisting(f.id), isA<StoreVerifiedClosed>());
    expect(f.events, [
      'catalog.read', 'artifact.inspect', 'vault.read',
      'artifact.verifyExisting', 'catalog.read',
    ]);
  });

  test('missing catalog never creates or reads a replacement key', () async {
    final f = _Fixture();
    expect(await f.lifecycle.verifyExisting(f.id),
        blocked(StoreBlock.missingCatalog));
    expect(f.events, ['catalog.read']);
    expect(f.key, isNull);
  });

  for (final (availability, reason) in [
    (KeyAvailability.missing, StoreBlock.missingKey),
    (KeyAvailability.locked, StoreBlock.keyLocked),
    (KeyAvailability.unavailable, StoreBlock.keyUnavailable),
  ]) {
    test('existing store blocks ${availability.name} without replacement',
        () async {
      final f = _Fixture()..seedReady();
      f.readOverride = availability;
      final original = f.key;
      expect(await f.lifecycle.verifyExisting(f.id), blocked(reason));
      expect(f.events, ['catalog.read', 'artifact.inspect', 'vault.read']);
      expect(f.key, same(original));
      expect(f.record?.phase, CatalogPhase.verifiedClosed);
    });
  }

  test('orphaned artifact or key blocks explicit provisioning', () async {
    final f = _Fixture()..artifact = StoreArtifact.existingCandidate;
    expect(await f.lifecycle.provisionNew(f.id),
        blocked(StoreBlock.artifactConflict));
    f.artifact = StoreArtifact.absent;
    f.key = StoreSecret('b' * 64);
    expect(await f.lifecycle.provisionNew(f.id),
        blocked(StoreBlock.artifactConflict));
    expect(f.record, isNull);
    expect(f.events, isNot(contains('vault.create')));
  });

  for (final stage in ['write', 'create', 'mark']) {
    test('interruption at $stage preserves marker and blocks repeat', () async {
      final f = _Fixture()
        ..failWrite = stage == 'write'
        ..failCreate = stage == 'create'
        ..failMark = stage == 'mark';
      expect(await f.lifecycle.provisionNew(f.id), isA<StoreBlocked>());
      final original = f.key;
      final artifact = f.artifact;
      expect(f.record?.phase, CatalogPhase.provisioning);
      f.events.clear();
      expect(await f.lifecycle.provisionNew(f.id),
          blocked(StoreBlock.interruptedProvisioning));
      expect(await f.lifecycle.verifyExisting(f.id),
          blocked(StoreBlock.interruptedProvisioning));
      expect(f.events, ['catalog.read', 'catalog.read']);
      expect(f.key, same(original));
      expect(f.artifact, artifact);
    });
  }

  test('key readback mismatch prevents database creation', () async {
    final f = _Fixture()..wrongReadback = true;
    expect(await f.lifecycle.provisionNew(f.id),
        blocked(StoreBlock.keyReadbackMismatch));
    expect(f.record?.phase, CatalogPhase.provisioning);
    expect(f.artifact, StoreArtifact.absent);
    expect(f.events, isNot(contains('artifact.createAndVerify')));
  });

  test('catalog identity and unsafe or missing artifact are blocked', () async {
    final f = _Fixture()..seedReady();
    f.record = StoreRecord(StoreId('2' * 32), CatalogPhase.verifiedClosed);
    expect(await f.lifecycle.verifyExisting(f.id),
        blocked(StoreBlock.catalogMismatch));
    f.record = StoreRecord(f.id, CatalogPhase.verifiedClosed);
    f.artifact = StoreArtifact.unsafeOrAmbiguous;
    expect(await f.lifecycle.verifyExisting(f.id),
        blocked(StoreBlock.artifactConflict));
    f.artifact = StoreArtifact.absent;
    expect(await f.lifecycle.verifyExisting(f.id),
        blocked(StoreBlock.missingArtifact));
    expect(f.events, isNot(contains('vault.read')));
  });

  test('failed verification preserves existing store and key', () async {
    final f = _Fixture()..seedReady();
    f.failVerify = true;
    final original = f.key;
    final outcome = await f.lifecycle.verifyExisting(f.id);
    expect(outcome, blocked(StoreBlock.verificationFailed));
    expect((outcome as StoreBlocked).quarantineRecommended, isTrue);
    expect(f.key, same(original));
    expect(f.artifact, StoreArtifact.existingCandidate);
    expect(f.events, isNot(contains('vault.create')));
  });

  test('concurrent admission is rejected, not queued', () async {
    final f = _Fixture()..inspectGate = Completer<void>();
    final pending = f.lifecycle.provisionNew(f.id);
    try {
      expect(await f.lifecycle.verifyExisting(f.id), blocked(StoreBlock.busy));
      expect(await f.lifecycle.provisionNew(f.id), blocked(StoreBlock.busy));
    } finally {
      f.inspectGate!.complete();
    }
    expect(await pending, isA<StoreVerifiedClosed>());
  });
}
