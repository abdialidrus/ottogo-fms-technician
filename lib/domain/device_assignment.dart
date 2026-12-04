import 'vehicle.dart';
import 'vehicle_download.dart';

enum AssignmentFailureKind { invalidResponse, identityMismatch, scopeMismatch,
  badRequest, notFound, conflict, unverifiedMapping }
class AssignmentFailure implements Exception {
  const AssignmentFailure(this.kind);
  final AssignmentFailureKind kind;
}

/// Separate namespace: never use these numeric identifiers as encoded IDs.
class HistoryIdentity {
  HistoryIdentity({required this.workspace, required this.encodedVehicleId,
    required this.numericVehicleId, required this.numericOrganizationId}) {
    if (encodedVehicleId.trim().isEmpty || numericVehicleId <= 0 || numericOrganizationId <= 0) {
      throw ArgumentError('Invalid history identity.');
    }
  }
  final VehicleWorkspace workspace;
  final String encodedVehicleId;
  final int numericVehicleId, numericOrganizationId;
}

class DeviceAssignmentRecord {
  const DeviceAssignmentRecord({required this.id, required this.vehicleId,
    required this.deviceId, required this.organizationId, required this.active,
    required this.assignedAt, required this.unassignedAt, required this.deviceActive,
    this.vehiclePlateNumber, this.vehicleNumber, this.vehicleName, this.vehicleType,
    this.organizationName, this.deviceExternalId, this.deviceSimNumber,
    this.deviceModel, this.deviceProtocol, this.isPlugAndPlay,
    this.dataSourceName, this.dataSourceCode});
  final int id, vehicleId, deviceId, organizationId;
  final bool active, deviceActive;
  final DateTime assignedAt;
  final DateTime? unassignedAt;
  final String? vehiclePlateNumber, vehicleNumber, vehicleName, vehicleType,
    organizationName, deviceExternalId, deviceSimNumber, deviceModel,
    deviceProtocol, dataSourceName, dataSourceCode;
  final bool? isPlugAndPlay;

  bool get inconsistentPeriod => (active && unassignedAt != null) ||
    (!active && unassignedAt == null) ||
    (unassignedAt?.isBefore(assignedAt) ?? false);
}

class DeviceAssignmentHistory {
  DeviceAssignmentHistory({required this.identity, required Iterable<DeviceAssignmentRecord> records,
    required this.fetchedAt}) : records = List.unmodifiable(records);
  final HistoryIdentity identity;
  final List<DeviceAssignmentRecord> records;
  final DateTime fetchedAt;
  // No total/revision or operation correlation documented.
  bool get completenessVerified => false;
}

abstract interface class AssignmentHistoryRemote {
  Future<DeviceAssignmentHistory> history(HistoryIdentity identity);
}

class AttachDeviceRequest {
  AttachDeviceRequest(this.deviceId) {
    if (deviceId.trim().isEmpty) throw ArgumentError('Device ID required.');
  }
  final String deviceId;
  Map<String,Object> toJson() => {'deviceId': deviceId};
}

class DeviceAssignmentResult {
  const DeviceAssignmentResult({required this.vehicleId, required this.deviceId,
    this.message, this.odometerSync});
  final String vehicleId, deviceId;
  final String? message;
  final OdometerSyncSummary? odometerSync;
}
class OdometerDispatchResult {
  const OdometerDispatchResult({required this.vehicleId, required this.odometerKm,
    required this.sync, this.message});
  final String vehicleId;
  final double odometerKm;
  final OdometerSyncSummary sync;
  final String? message;
}

/// Local documentation only; no HTTP dispatch or automatic retry.
enum AssignmentKind { attach, detach, replace, syncOdometer }
class AssignmentIntent {
  AssignmentIntent({required this.workspace, required this.vehicleId,
    required this.kind, required this.recordedAt, this.expectedDeviceId, this.newDeviceId}) {
    bool valid(String? v) => v != null && v.trim().isNotEmpty;
    if (!valid(vehicleId) ||
        (kind == AssignmentKind.attach && (!valid(newDeviceId) || expectedDeviceId != null)) ||
        (kind == AssignmentKind.detach && (!valid(expectedDeviceId) || newDeviceId != null)) ||
        (kind == AssignmentKind.replace && (!valid(expectedDeviceId) || !valid(newDeviceId) || expectedDeviceId == newDeviceId)) ||
        (kind == AssignmentKind.syncOdometer && (!valid(expectedDeviceId) || newDeviceId != null))) {
      throw ArgumentError('Invalid assignment intent.');
    }
  }
  final VehicleWorkspace workspace;
  final String vehicleId;
  final AssignmentKind kind;
  final DateTime recordedAt;
  final String? expectedDeviceId, newDeviceId;
}
enum AssignmentReview { scopeMismatch, inactiveVehicle, changedAssignment, reviewRequired }

/// A fresh scoped read can detect some conflicts, but cannot make the mutation
/// atomic. No branch here permits execution.
AssignmentReview reviewAssignment(AssignmentIntent intent, Vehicle current) {
  if (current.id != intent.vehicleId || !intent.workspace.includes(current)) {
    return AssignmentReview.scopeMismatch;
  }
  if (!current.active) return AssignmentReview.inactiveVehicle;
  if (current.device?.id != intent.expectedDeviceId) return AssignmentReview.changedAssignment;
  return AssignmentReview.reviewRequired;
}
