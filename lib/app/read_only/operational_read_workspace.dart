import 'dart:async';
import 'dart:convert';

import '../../core/domain/failure/failure.dart';
import '../../core/domain/result/result.dart';
import '../../core/network/api_client.dart';
import '../../core/network/scoped_read_client.dart';
import '../../core/session/domain/profile_entitlement_facts.dart';
import '../../core/session/domain/session_fault_policy.dart';
import '../../core/storage/domain/storage_identity.dart';
import '../../core/storage/domain/workspace_admission.dart';
import '../../domain/device_assignment.dart';
import '../../domain/device_download.dart';
import '../../domain/fuel_calibration.dart';
import '../../domain/gps_device.dart';
import '../../domain/master_data.dart';
import '../../domain/vehicle.dart';
import '../../domain/vehicle_download.dart';
import '../../features/device_assignment/data/guarded_assignment_history_remote.dart';
import '../../features/device_assignment/domain/assignment_history_repository.dart';
import '../../features/device_assignment/domain/vehicle_operations_read_source.dart';
import '../../features/fuel_calibration/data/guarded_fuel_read_remote.dart';
import '../../features/fuel_calibration/domain/fuel_read_repository.dart';
import '../../features/gps_devices/data/guarded_device_remote.dart';
import '../../features/gps_devices/domain/gps_read_repository.dart';
import '../../features/master_data/data/guarded_master_data_remote.dart';
import '../../features/master_data/domain/master_data_repository.dart';
import '../../features/master_data/domain/master_reference_catalog.dart';
import '../../features/vehicles/data/guarded_vehicle_remote.dart';
import '../../features/vehicles/domain/vehicle_read_repository.dart';

/// Unregistered composition seam for the future accepted session owner.
/// Never construct from Auth Preview or synthetic grants. The operational
/// policy currently denies every read before repository or token access.
final class OperationalReadWorkspace {
  OperationalReadWorkspace({
    required ApiClient client,
    required WorkspaceAdmission admission,
    required WorkspaceTicket ticket,
    required ProfileEntitlementFacts facts,
    required bool Function() isSessionCurrent,
    required String? Function() token,
    required DateTime Function() clock,
  }) : _admission = admission, _ticket = ticket, _facts = facts,
       _isSessionCurrent = isSessionCurrent {
    final scope = ticket.workspace;
    if (facts.owner != scope.owner || client.origin != scope.owner.apiBase.origin ||
        !admission.accepts(ticket, scope)) {
      throw ArgumentError('Read workspace identity mismatch.');
    }
    final account = MasterScope(origin: scope.owner.apiBase.origin,
      accountId: scope.owner.accountId,
      scopeKey: jsonEncode([scope.owner.environment.name, scope.organizationId,
        scope.groupId, scope.epoch]));
    final workspace = VehicleWorkspace(account: account,
      organizationId: scope.organizationId, groupId: scope.groupId);
    final gpsScope = DeviceScope(account: account,
      organizationId: scope.organizationId, groupId: scope.groupId);
    bool masterCurrent() => _allows(TechnicianOperation.masterRead);
    bool vehicleCurrent() => _allows(TechnicianOperation.vehicleRead);
    bool referencesCurrent() => _canRead(TechnicianOperation.masterRead, requiresVehicle: true);
    bool gpsCurrent() => _allows(TechnicianOperation.gpsRead);
    bool meterCurrent() => _canRead(TechnicianOperation.meterRead, requiresVehicle: true);
    bool fuelCurrent() => _canRead(TechnicianOperation.fuelRead, requiresVehicle: true);
    bool historyCurrent() => _canRead(TechnicianOperation.assignmentHistoryRead, requiresVehicle: true);
    GuardedVehicleRemote vehicleRemote(bool Function() current) => GuardedVehicleRemote(
      client: client, workspace: workspace, token: token,
      isScopeCurrent: current, cancellation: _cancellation);
    VehicleReadRepository vehicleRepository(bool Function() current) => VehicleReadRepository(
      remote: vehicleRemote(current), workspace: workspace,
      isScopeCurrent: current, clock: clock);

    _master = ScopedMasterDataRepository(
      remote: GuardedMasterDataRemote(client: client, scope: account,
        token: token, isScopeCurrent: masterCurrent, cancellation: _cancellation),
      scope: account, isScopeCurrent: masterCurrent, clock: clock);
    _referenceMaster = ScopedMasterDataRepository(
      remote: GuardedMasterDataRemote(client: client, scope: account,
        token: token, isScopeCurrent: referencesCurrent, cancellation: _cancellation),
      scope: account, isScopeCurrent: referencesCurrent, clock: clock);
    _referenceVehicles = vehicleRepository(referencesCurrent);
    _vehicles = vehicleRepository(vehicleCurrent);
    _meters = vehicleRepository(meterCurrent);
    _gps = GpsReadRepository(
      remote: GuardedDeviceRemote(client: client, scope: gpsScope,
        token: token, isScopeCurrent: gpsCurrent, cancellation: _cancellation),
      scope: gpsScope, isScopeCurrent: gpsCurrent, clock: clock);
    _fuel = FuelReadRepository(
      remote: GuardedFuelReadRemote(client: client, workspace: workspace,
        vehicleRemote: vehicleRemote(fuelCurrent), token: token,
        isScopeCurrent: fuelCurrent, cancellation: _cancellation, clock: clock),
      workspace: workspace, isScopeCurrent: fuelCurrent);
    _history = AssignmentHistoryRepository(
      remote: GuardedAssignmentHistoryRemote(client: client, workspace: workspace,
        vehicleRemote: vehicleRemote(historyCurrent), token: token,
        isScopeCurrent: historyCurrent, cancellation: _cancellation, clock: clock,
        isTrustedMapping: (_) => false),
      workspace: workspace, isScopeCurrent: historyCurrent);
    _workspace = workspace;
    _clock = clock;
  }

  final WorkspaceAdmission _admission;
  final WorkspaceTicket _ticket;
  final ProfileEntitlementFacts _facts;
  final bool Function() _isSessionCurrent;
  final _cancellation = ScopedReadCancellation();
  late final VehicleWorkspace _workspace;
  late final DateTime Function() _clock;
  late final ScopedMasterDataRepository _master, _referenceMaster;
  late final VehicleReadRepository _vehicles, _meters, _referenceVehicles;
  late final GpsReadRepository _gps;
  late final FuelReadRepository _fuel;
  late final AssignmentHistoryRepository _history;
  final _blocked = <TechnicianOperation>{};
  Future<void>? _settlement;
  bool _revoked = false;
  SessionFaultAction? _lastFault;

  WorkspaceIdentity get scope => _ticket.workspace;
  VehicleWorkspace get vehicleWorkspace => _workspace;
  DeviceScope get gpsScope => DeviceScope(account: _workspace.account,
    organizationId: scope.organizationId, groupId: scope.groupId);
  SessionFaultAction? get lastFault => _lastFault;

  bool _allows(TechnicianOperation operation) =>
    !_revoked && !_cancellation.cancelled && !_blocked.contains(operation) &&
    _admission.accepts(_ticket, scope) &&
    OperationalEntitlementPolicy.permitsRead(_facts, scope, operation) &&
    _isSessionCurrent();

  bool _canRead(TechnicianOperation operation, {bool requiresVehicle = false}) =>
    _allows(operation) && (!requiresVehicle || _allows(TechnicianOperation.vehicleRead));

  /// One operation at a time, including multi-page and prerequisite reads.
  /// No automatic retry, persistence or publication. Caller must recheck
  /// mayExpose at synchronous publication.
  Future<Result<T>> _read<T>(TechnicianOperation operation,
    Future<Result<T>> Function() action, {bool requiresVehicle = false}) async {
    if (!_canRead(operation, requiresVehicle: requiresVehicle)) {
      return const Result.error(AuthorizationFailure());
    }
    if (_settlement != null) return const Result.error(InvalidOperationFailure());
    final settled = Completer<void>();
    _settlement = settled.future;
    try {
      final result = await action();
      if (!_canRead(operation, requiresVehicle: requiresVehicle)) {
        revoke();
        return const Result.error(CancelledFailure());
      }
      if (result case Err<T>(:final failure)) {
        final fault = SessionFaultPolicy.evaluate(failure, SessionFaultContext.scopedResource);
        _lastFault = fault;
        switch (fault) {
          case SessionFaultAction.suspendAndHide:
          case SessionFaultAction.invalidateAndClose:
            revoke();
            break;
          case SessionFaultAction.blockAffectedScope:
            _blocked.add(operation);
            // Prerequisite failure attribution is not always available.
            if (requiresVehicle) _blocked.add(TechnicianOperation.vehicleRead);
            break;
          case SessionFaultAction.discardCancelled:
            break;
        }
      }
      return result;
    } on Object {
      revoke();
      rethrow;
    } finally {
      _settlement = null;
      settled.complete();
    }
  }

  bool mayExpose(TechnicianOperation operation) => switch (operation) {
    TechnicianOperation.masterRead || TechnicianOperation.vehicleRead ||
    TechnicianOperation.gpsRead => _canRead(operation),
    TechnicianOperation.meterRead || TechnicianOperation.fuelRead ||
    TechnicianOperation.assignmentHistoryRead => _canRead(operation, requiresVehicle: true),
    _ => false,
  };

  // Only selected organization detail; no unscoped organization listing.
  Future<Result<Organization>> organization() =>
    _read(TechnicianOperation.masterRead, () => _master.organization(scope.organizationId));
  // Only references from the scoped vehicle observation; no global catalog
  // listing or data-source lookup until their scope semantics are verified.
  Future<Result<MasterReferenceCatalog>> references() =>
    _read(TechnicianOperation.masterRead, () async {
      final organization = await _referenceMaster.organization(scope.organizationId);
      if (organization case Err<Organization>(:final failure)) {
        return Result.error(failure);
      }
      if (!_canRead(TechnicianOperation.masterRead, requiresVehicle: true)) {
        return const Result.error(CancelledFailure());
      }
      final vehicles = await _referenceVehicles.stage();
      if (vehicles case Err<VehicleSnapshot>(:final failure)) {
        return Result.error(failure);
      }
      if (!_canRead(TechnicianOperation.masterRead, requiresVehicle: true)) {
        return const Result.error(CancelledFailure());
      }
      try {
        return Result.ok(MasterReferenceCatalog.fromVehicles(expected: _workspace,
          organization: (organization as Ok<Organization>).value,
          snapshot: (vehicles as Ok<VehicleSnapshot>).value));
      } on ArgumentError {
        return const Result.error(InvalidResponseFailure());
      }
    }, requiresVehicle: true);

  bool mayExposeReferences() =>
    _canRead(TechnicianOperation.masterRead, requiresVehicle: true);

  Future<Result<VehicleSnapshot>> vehicles() =>
    _read(TechnicianOperation.vehicleRead, _vehicles.stage);
  Future<Result<Vehicle>> vehicle(String id) =>
    _read(TechnicianOperation.vehicleRead, () => _vehicles.detail(id));
  Future<Result<Vehicle>> vehicleByPlate(String plate) =>
    _read(TechnicianOperation.vehicleRead, () => _vehicles.byPlate(plate));
  Future<Result<DeviceDownloadCandidate>> gpsInventory() =>
    _read(TechnicianOperation.gpsRead, _gps.stage);
  Future<Result<GpsDevice>> gps(String id) =>
    _read(TechnicianOperation.gpsRead, () => _gps.detail(id));
  Future<Result<VehicleMeter>> meter(String vehicleId) =>
    _read(TechnicianOperation.meterRead, () => _meters.meter(vehicleId), requiresVehicle: true);
  /// Sequential read bracket, not atomic proof of assignment stability.
  /// Every request uses the meter + vehicle guard and the same read owner.
  Future<Result<VehicleOperationsObservation>> observeVehicleOperations(String vehicleId) =>
    _read<VehicleOperationsObservation>(TechnicianOperation.meterRead, () async {
      final first = await _meters.detail(vehicleId);
      if (first case Err<Vehicle>(:final failure)) return Result.error(failure);
      final before = (first as Ok<Vehicle>).value;
      final reading = await _meters.meter(vehicleId);
      if (reading case Err<VehicleMeter>(:final failure)) return Result.error(failure);
      final last = await _meters.detail(vehicleId);
      if (last case Err<Vehicle>(:final failure)) return Result.error(failure);
      final after = (last as Ok<Vehicle>).value;
      if (before.id != after.id || before.active != after.active ||
          before.device?.id != after.device?.id) {
        return const Result.error(ConflictFailure());
      }
      try {
        return Result.ok(VehicleOperationsObservation(workspace: _workspace,
          vehicle: after, meter: (reading as Ok<VehicleMeter>).value,
          observedAt: _clock().toUtc()));
      } on ArgumentError {
        return const Result.error(InvalidResponseFailure());
      }
    }, requiresVehicle: true);

  Future<Result<AdjustmentHistory>> adjustmentLogs(String vehicleId) =>
    _read(TechnicianOperation.meterRead, () => _meters.adjustmentLogs(vehicleId), requiresVehicle: true);
  Future<Result<List<FuelCalibration>>> fuelCalibrations(String vehicleId) =>
    _read(TechnicianOperation.fuelRead, () => _fuel.listForVehicle(vehicleId), requiresVehicle: true);
  Future<Result<FuelCalibrationSnapshot>> fuelSnapshot(FuelSelection selection) =>
    _read(TechnicianOperation.fuelRead, () => _fuel.snapshot(selection), requiresVehicle: true);

  /// Numeric mapping remains deliberately denied even after read approval.
  Future<Result<DeviceAssignmentHistory>> assignmentHistory(HistoryIdentity identity) =>
    _read(TechnicianOperation.assignmentHistoryRead, () {
      if (!_workspace.matches(identity.workspace)) {
        return Future<Result<DeviceAssignmentHistory>>.value(
          const Result.error(AuthorizationFailure()));
      }
      return _history.history(identity);
    }, requiresVehicle: true);

  /// The trusted owner must invoke synchronously on logout/scope change.
  /// Does not invalidate another owner's ticket or close shared transport.
  void revoke() {
    if (_revoked) return;
    _revoked = true;
    _cancellation.cancel();
  }

  Future<void> drain() async {
    revoke();
    await _settlement;
  }
}
