import '../../../core/storage/domain/storage_identity.dart';
import '../../../core/storage/domain/store_lifecycle_models.dart';
import 'fuel_candidate_limits.dart';

final class FuelCandidatePartition {
  FuelCandidatePartition({required this.binding, required this.workspace}) {
    final owner = binding.owner;
    final store = switch (owner.accountId) {
      'synthetic-fuel-a' => 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee',
      'synthetic-fuel-b' => 'ffffffffffffffffffffffffffffffff',
      _ => null,
    };
    if (owner != workspace.owner ||
        owner.environment != StorageEnvironment.development ||
        owner.apiBase != Uri.parse('https://fuel-fixture.example.invalid/api/') ||
        store == null || store != binding.storeId.value) {
      throw ArgumentError('Invalid fuel fixture partition.');
    }
  }

  static AccountStoreBinding get fixtureBinding => AccountStoreBinding(
    owner: AccountStoreIdentity(environment: StorageEnvironment.development,
      apiBase: Uri.parse('https://fuel-fixture.example.invalid/api/'),
      accountId: 'synthetic-fuel-a'),
    storeId: StoreId('eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee'),
  );

  final AccountStoreBinding binding;
  final WorkspaceIdentity workspace;

  @override
  bool operator ==(Object other) => other is FuelCandidatePartition &&
      other.binding == binding && other.workspace == workspace;
  @override
  int get hashCode => Object.hash(binding, workspace);
  @override
  String toString() => 'FuelCandidatePartition(redacted)';
}

final class FuelCandidateTarget {
  FuelCandidateTarget({required this.partition, required String vehicleId,
    required String calibrationId})
      : vehicleId = FuelCandidateLimits.id(vehicleId),
        calibrationId = FuelCandidateLimits.id(calibrationId);

  final FuelCandidatePartition partition;
  final String vehicleId, calibrationId;

  @override
  bool operator ==(Object other) => other is FuelCandidateTarget &&
      other.partition == partition && other.vehicleId == vehicleId &&
      other.calibrationId == calibrationId;
  @override
  int get hashCode => Object.hash(partition, vehicleId, calibrationId);
  @override
  String toString() => 'FuelCandidateTarget(redacted)';
}

final class FuelSnapshotIdentity {
  FuelSnapshotIdentity({required this.target, required String generationId})
      : generationId = FuelCandidateLimits.id(generationId);
  final FuelCandidateTarget target;
  final String generationId;
  @override
  bool operator ==(Object other) => other is FuelSnapshotIdentity &&
      other.target == target && other.generationId == generationId;
  @override
  int get hashCode => Object.hash(target, generationId);
  @override
  String toString() => 'FuelSnapshotIdentity(redacted)';
}

final class FuelObservationInterval {
  FuelObservationInterval({required this.from, required this.through}) {
    FuelCandidateLimits.utc(from);
    FuelCandidateLimits.utc(through);
    if (through.isBefore(from)) throw ArgumentError('Invalid fuel observation interval.');
  }
  final DateTime from, through;
}

enum FuelPointCoverage { unverified }

final class FuelSnapshotManifest {
  FuelSnapshotManifest({required this.identity, required this.vehicleInterval,
    required this.masterInterval, required this.pointsInterval, required this.pointCount}) {
    if (masterInterval.from.isBefore(vehicleInterval.through) ||
        pointsInterval.from.isBefore(masterInterval.through) ||
        pointCount < 0 || pointCount > FuelCandidateLimits.maxPoints) {
      throw ArgumentError('Invalid fuel fixture manifest.');
    }
  }
  final FuelSnapshotIdentity identity;
  final FuelObservationInterval vehicleInterval, masterInterval, pointsInterval;
  final int pointCount;
  FuelPointCoverage get coverage => FuelPointCoverage.unverified;
  bool get completenessVerified => false;
  DateTime get observedFrom => vehicleInterval.from;
  DateTime get observedThrough => pointsInterval.through;
}

final class FuelCandidateVehicle {
  FuelCandidateVehicle({required String id, required String organizationId,
    required Iterable<String> groupIds, required this.active})
      : id = FuelCandidateLimits.id(id),
        organizationId = FuelCandidateLimits.id(organizationId),
        groupIds = _groups(groupIds);

  static List<String> _groups(Iterable<String> input) {
    final result = <String>{};
    for (final group in input) {
      if (result.length >= FuelCandidateLimits.maxGroups ||
          !result.add(FuelCandidateLimits.id(group))) {
        throw ArgumentError('Invalid fuel group evidence.');
      }
    }
    if (result.isEmpty) throw ArgumentError('Explicit fuel group required.');
    return List.unmodifiable(result);
  }

  final String id, organizationId;
  final List<String> groupIds;
  final bool active;
  int get logicalBytes => FuelCandidateLimits.measure(
    [id, organizationId, ...groupIds], allowance: 64 + 16 * groupIds.length);
  @override
  String toString() => 'FuelCandidateVehicle(redacted)';
}

/// Selected master only. Preview points are not stored here.
final class FuelCandidateMaster {
  FuelCandidateMaster({required String id, required String vehicleId,
    required String nestedVehicleId, required String organizationId,
    required this.active, required this.vehicleActive, required num tankCapacityL,
    required DateTime createdAt, String? plateNumber, String? vehicleName})
      : id = FuelCandidateLimits.id(id), vehicleId = FuelCandidateLimits.id(vehicleId),
        nestedVehicleId = FuelCandidateLimits.id(nestedVehicleId),
        organizationId = FuelCandidateLimits.id(organizationId),
        tankCapacityL = FuelCandidateLimits.binary64(tankCapacityL),
        createdAt = FuelCandidateLimits.utc(createdAt),
        plateNumber = FuelCandidateLimits.text(plateNumber),
        vehicleName = FuelCandidateLimits.text(vehicleName) {
    if (this.vehicleId != this.nestedVehicleId) {
      throw ArgumentError('Fuel fixture nested vehicle mismatch.');
    }
  }

  final String id, vehicleId, nestedVehicleId, organizationId;
  final bool active, vehicleActive;
  final double tankCapacityL;
  final DateTime createdAt;
  final String? plateNumber, vehicleName;
  int get logicalBytes => FuelCandidateLimits.measure(
    [id, vehicleId, nestedVehicleId, organizationId, plateNumber, vehicleName],
    allowance: 96);
  @override
  String toString() => 'FuelCandidateMaster(redacted)';
}

final class FuelCandidatePoint {
  FuelCandidatePoint({required String id, required String calibrationId,
    required this.measurement, required this.active, required DateTime createdAt})
      : id = FuelCandidateLimits.id(id),
        calibrationId = FuelCandidateLimits.id(calibrationId),
        createdAt = FuelCandidateLimits.utc(createdAt);
  final String id, calibrationId;
  final FuelCandidateMeasurement measurement;
  final bool active;
  final DateTime createdAt;
  int get logicalBytes => FuelCandidateLimits.measure([id, calibrationId], allowance: 64);
  bool sameAs(FuelCandidatePoint other) => id == other.id &&
      calibrationId == other.calibrationId && active == other.active &&
      createdAt == other.createdAt && measurement.sameAs(other.measurement);
  @override
  String toString() => 'FuelCandidatePoint(redacted)';
}

final class FuelCandidateSnapshot {
  factory FuelCandidateSnapshot({required FuelSnapshotManifest manifest,
    required FuelCandidateVehicle vehicle, required FuelCandidateMaster master,
    required Iterable<FuelCandidatePoint> points}) {
    final target = manifest.identity.target;
    final scope = target.partition.workspace;
    if (vehicle.id != target.vehicleId || master.vehicleId != target.vehicleId ||
        master.id != target.calibrationId ||
        vehicle.organizationId != scope.organizationId ||
        master.organizationId != scope.organizationId ||
        !vehicle.groupIds.contains(scope.groupId) ||
        vehicle.active != master.vehicleActive) {
      throw ArgumentError('Fuel fixture scope or vehicle observation mismatch.');
    }
    final rows = <String, FuelCandidatePoint>{};
    var bytes = 128 + vehicle.logicalBytes + master.logicalBytes;
    for (final point in points) {
      if (rows.length >= manifest.pointCount || rows.containsKey(point.id) ||
          point.calibrationId != target.calibrationId) {
        throw ArgumentError('Invalid dedicated fuel fixture point.');
      }
      bytes += point.logicalBytes;
      if (bytes > FuelCandidateLimits.maxSnapshotBytes) {
        throw ArgumentError('Fuel fixture snapshot budget exceeded.');
      }
      rows[point.id] = point;
    }
    if (rows.length != manifest.pointCount || bytes > FuelCandidateLimits.maxSnapshotBytes) {
      throw ArgumentError('Fuel fixture snapshot count or budget mismatch.');
    }
    return FuelCandidateSnapshot._(manifest, vehicle, master, Map.unmodifiable(rows), bytes);
  }
  const FuelCandidateSnapshot._(this.manifest, this.vehicle, this.master, this.points, this.logicalBytes);
  final FuelSnapshotManifest manifest;
  final FuelCandidateVehicle vehicle;
  final FuelCandidateMaster master;
  final Map<String, FuelCandidatePoint> points;
  final int logicalBytes;
  FuelSnapshotIdentity get identity => manifest.identity;
  bool get isEmpty => points.isEmpty;
  @override
  String toString() => 'FuelCandidateSnapshot(redacted)';
}
