import '../../../core/storage/domain/storage_identity.dart';
import '../../../core/storage/domain/store_lifecycle_models.dart';
import 'inventory_candidate_limits.dart';
import 'inventory_candidate_rows.dart';

enum InventoryGenerationKind { vehicle, gps }
enum InventoryCoverage { completeObserved, unverified }

/// Dedicated fixture namespace. Exact paired owner/store only; construction
/// is structural, never authentication or a session grant.
final class InventoryCandidatePartition {
  InventoryCandidatePartition({required this.binding, required this.workspace}) {
    final owner = binding.owner;
    final accountStore = switch (owner.accountId) {
      'synthetic-inventory-a' => 'cccccccccccccccccccccccccccccccc',
      'synthetic-inventory-b' => 'dddddddddddddddddddddddddddddddd',
      _ => null,
    };
    if (owner != workspace.owner ||
        owner.environment != StorageEnvironment.development ||
        owner.apiBase != Uri.parse('https://inventory-fixture.example.invalid/api/') ||
        accountStore == null || binding.storeId.value != accountStore) {
      throw ArgumentError('Invalid inventory fixture partition.');
    }
  }

  static AccountStoreBinding get fixtureBinding => AccountStoreBinding(
    owner: AccountStoreIdentity(
      environment: StorageEnvironment.development,
      apiBase: Uri.parse('https://inventory-fixture.example.invalid/api/'),
      accountId: 'synthetic-inventory-a',
    ),
    storeId: StoreId('cccccccccccccccccccccccccccccccc'),
  );

  final AccountStoreBinding binding;
  final WorkspaceIdentity workspace;

  @override
  bool operator ==(Object other) => other is InventoryCandidatePartition &&
      other.binding == binding && other.workspace == workspace;
  @override
  int get hashCode => Object.hash(binding, workspace);
  @override
  String toString() => 'InventoryCandidatePartition(redacted)';
}

final class InventoryGenerationIdentity {
  InventoryGenerationIdentity({
    required this.partition, required this.kind, required String generationId,
  }) : generationId = InventoryCandidateLimits.id(generationId);

  final InventoryCandidatePartition partition;
  final InventoryGenerationKind kind;
  final String generationId;

  @override
  bool operator ==(Object other) => other is InventoryGenerationIdentity &&
      other.partition == partition && other.kind == kind &&
      other.generationId == generationId;
  @override
  int get hashCode => Object.hash(partition, kind, generationId);
  @override
  String toString() => 'InventoryGenerationIdentity(redacted)';
}

final class InventoryObservationInterval {
  InventoryObservationInterval({required this.from, required this.through}) {
    if (!from.isUtc || !through.isUtc || through.isBefore(from)) {
      throw ArgumentError('Invalid inventory observation interval.');
    }
  }

  final DateTime from, through;
}

/// Aggregate nested pagination evidence, not proof of actual server traversal.
final class InventoryVehicleManifest {
  InventoryVehicleManifest({
    required this.identity,
    required this.interval,
    required this.expectedTotal,
    required this.recordCount,
    required this.pageCount,
    required this.effectivePageSize,
  }) {
    if (identity.kind != InventoryGenerationKind.vehicle ||
        effectivePageSize < 1 || effectivePageSize > requestedPageSize ||
        expectedTotal < 0 || expectedTotal > InventoryCandidateLimits.maxRecords ||
        recordCount != expectedTotal || pageCount < 1 ||
        pageCount > InventoryCandidateLimits.maxPages) {
      throw ArgumentError('Invalid vehicle fixture manifest.');
    }
    final pages = expectedTotal == 0 ? 1 :
        (expectedTotal + effectivePageSize - 1) ~/ effectivePageSize;
    if (pages != pageCount) throw ArgumentError('Invalid vehicle page evidence.');
  }

  final InventoryGenerationIdentity identity;
  final InventoryObservationInterval interval;
  final int expectedTotal, recordCount, pageCount, effectivePageSize;
  int get requestedPageSize => InventoryCandidateLimits.vehiclePageSize;
  InventoryCoverage get coverage => InventoryCoverage.completeObserved;
}

/// No server total, effective limit, or verified completeness. Page count
/// includes the observed empty terminal response. D must prove each page.
final class InventoryGpsManifest {
  InventoryGpsManifest({
    required this.identity,
    required this.listInterval,
    required this.unassignedInterval,
    required this.recordCount,
    required this.pageCount,
    required this.unassignedCount,
    required bool observedTerminalEmpty,
  }) {
    final nonemptyPages = pageCount - 1;
    if (identity.kind != InventoryGenerationKind.gps || !observedTerminalEmpty ||
        pageCount < 1 || pageCount > InventoryCandidateLimits.maxPages ||
        recordCount < nonemptyPages ||
        recordCount > nonemptyPages * requestedPageSize ||
        recordCount > InventoryCandidateLimits.maxRecords ||
        unassignedCount < 0 || unassignedCount > recordCount ||
        unassignedInterval.from.isBefore(listInterval.through)) {
      throw ArgumentError('Invalid GPS fixture manifest.');
    }
  }

  final InventoryGenerationIdentity identity;
  final InventoryObservationInterval listInterval, unassignedInterval;
  final int recordCount, pageCount, unassignedCount;
  int get requestedPageSize => InventoryCandidateLimits.gpsPageSize;
  bool get observedTerminalEmpty => true;
  bool get completenessVerified => false;
  InventoryCoverage get coverage => InventoryCoverage.unverified;
}

sealed class InventoryCandidateGeneration {
  const InventoryCandidateGeneration();
  InventoryGenerationIdentity get identity;
  InventoryCoverage get coverage;
  DateTime get observedFrom;
  DateTime get observedThrough;
  int get logicalBytes;
  @override
  String toString() => 'InventoryCandidateGeneration(redacted)';
}

final class InventoryVehicleGeneration extends InventoryCandidateGeneration {
  factory InventoryVehicleGeneration({
    required InventoryVehicleManifest manifest,
    required Iterable<InventoryVehicleRow> rows,
  }) {
    final scope = manifest.identity.partition.workspace;
    final copy = <InventoryVehicleRow>[];
    final seen = <String>{};
    var bytes = 0;
    for (final row in rows) {
      if (copy.length >= manifest.recordCount ||
          row.organizationId != scope.organizationId ||
          !row.groupIds.contains(scope.groupId) || !seen.add(row.id)) {
        throw ArgumentError('Invalid vehicle fixture payload.');
      }
      bytes += row.logicalBytes;
      if (bytes > InventoryCandidateLimits.maxLogicalBytes) {
        throw ArgumentError('Inventory fixture payload budget exceeded.');
      }
      copy.add(row);
    }
    if (copy.length != manifest.recordCount) {
      throw ArgumentError('Vehicle fixture record count mismatch.');
    }
    return InventoryVehicleGeneration._(manifest, List.unmodifiable(copy), bytes);
  }

  const InventoryVehicleGeneration._(this.manifest, this.rows, this.logicalBytes);
  final InventoryVehicleManifest manifest;
  final List<InventoryVehicleRow> rows;
  @override
  final int logicalBytes;
  @override
  InventoryGenerationIdentity get identity => manifest.identity;
  @override
  InventoryCoverage get coverage => manifest.coverage;
  @override
  DateTime get observedFrom => manifest.interval.from;
  @override
  DateTime get observedThrough => manifest.interval.through;
}

final class InventoryGpsGeneration extends InventoryCandidateGeneration {
  factory InventoryGpsGeneration({
    required InventoryGpsManifest manifest,
    required Iterable<InventoryGpsRow> rows,
    required Iterable<InventoryUnassignedEvidence> unassigned,
  }) {
    final scope = manifest.identity.partition.workspace;
    final copy = <InventoryGpsRow>[];
    final byId = <String, InventoryGpsRow>{};
    final membership = <InventoryUnassignedEvidence>[];
    final seen = <String>{};
    var bytes = 0;
    void addBytes(int value) {
      bytes += value;
      if (bytes > InventoryCandidateLimits.maxLogicalBytes) {
        throw ArgumentError('Inventory fixture payload budget exceeded.');
      }
    }
    for (final row in rows) {
      if (copy.length >= manifest.recordCount ||
          row.group.organizationId != scope.organizationId ||
          row.group.id != scope.groupId || !row.group.active ||
          byId.containsKey(row.id)) {
        throw ArgumentError('Invalid GPS fixture payload.');
      }
      addBytes(row.logicalBytes);
      byId[row.id] = row;
      copy.add(row);
    }
    if (copy.length != manifest.recordCount) {
      throw ArgumentError('GPS fixture record count mismatch.');
    }
    for (final evidence in unassigned) {
      final device = byId[evidence.deviceId];
      if (membership.length >= manifest.unassignedCount || device == null ||
          device.active != evidence.active || !seen.add(evidence.deviceId)) {
        throw ArgumentError('Invalid GPS fixture intersection.');
      }
      addBytes(evidence.logicalBytes);
      membership.add(evidence);
    }
    if (membership.length != manifest.unassignedCount) {
      throw ArgumentError('GPS fixture intersection count mismatch.');
    }
    return InventoryGpsGeneration._(
      manifest, List.unmodifiable(copy), List.unmodifiable(membership), bytes,
    );
  }

  const InventoryGpsGeneration._(
    this.manifest, this.rows, this.unassigned, this.logicalBytes,
  );
  final InventoryGpsManifest manifest;
  final List<InventoryGpsRow> rows;
  final List<InventoryUnassignedEvidence> unassigned;
  @override
  final int logicalBytes;
  @override
  InventoryGenerationIdentity get identity => manifest.identity;
  @override
  InventoryCoverage get coverage => manifest.coverage;
  @override
  DateTime get observedFrom => manifest.listInterval.from;
  @override
  DateTime get observedThrough => manifest.unassignedInterval.through;
}
