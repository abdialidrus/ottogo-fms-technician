import 'package:bloc/bloc.dart';

import '../../../../core/domain/failure/failure.dart';
import '../../../../core/domain/result/result.dart';
import '../../../../domain/device_assignment.dart';
import '../../../../domain/vehicle.dart';
import '../../../../domain/vehicle_download.dart';
import '../../domain/vehicle_operations_read_source.dart';

enum OperationsHistoryKind { assignment, meter }

final class VehicleOperationsHistoryState {
  const VehicleOperationsHistoryState({this.assignment, this.adjustments,
    this.busy = false, this.failure});
  final DeviceAssignmentHistory? assignment;
  final AdjustmentHistory? adjustments;
  final bool busy;
  final Failure? failure;
}

/// One selected vehicle, no retained stale history or persistence.
final class VehicleOperationsHistoryCubit extends Cubit<VehicleOperationsHistoryState> {
  VehicleOperationsHistoryCubit(this._source, this.vehicleId, this.kind)
    : _workspace = _source.workspace, super(const VehicleOperationsHistoryState());
  final VehicleOperationsReadSource _source;
  final VehicleWorkspace _workspace;
  final String vehicleId;
  final OperationsHistoryKind kind;
  bool _revoked = false, _pending = false;

  bool get visible => !isClosed && !_revoked && _source.isCurrent &&
    _workspace.matches(_source.workspace);
  void revoke() {
    _revoked = true;
    if (!isClosed) emit(const VehicleOperationsHistoryState(failure: AuthorizationFailure()));
  }

  Future<void> refresh() async {
    if (isClosed || _pending) return;
    if (!visible) { revoke(); return; }
    _pending = true;
    emit(const VehicleOperationsHistoryState(busy: true));
    try {
      if (kind == OperationsHistoryKind.assignment) {
        final result = await _source.history(vehicleId);
        if (!visible) { revoke(); return; }
        switch (result) {
          case Ok<DeviceAssignmentHistory>(:final value):
            if (!_workspace.matches(value.identity.workspace) ||
                value.identity.encodedVehicleId != vehicleId ||
                value.records.any((row) => row.vehicleId != value.identity.numericVehicleId ||
                  row.organizationId != value.identity.numericOrganizationId) ||
                value.records.map((row) => row.id).toSet().length != value.records.length) {
              revoke(); return;
            }
            emit(VehicleOperationsHistoryState(assignment: value));
          case Err<DeviceAssignmentHistory>(:final failure):
            emit(VehicleOperationsHistoryState(failure: failure));
        }
      } else {
        final result = await _source.adjustments(vehicleId);
        if (!visible) { revoke(); return; }
        switch (result) {
          case Ok<AdjustmentHistory>(:final value):
            if (value.vehicleId != vehicleId || value.total < value.items.length ||
                value.items.map((row) => row.id).toSet().length != value.items.length) {
              revoke(); return;
            }
            emit(VehicleOperationsHistoryState(adjustments: value));
          case Err<AdjustmentHistory>(:final failure):
            emit(VehicleOperationsHistoryState(failure: failure));
        }
      }
    } on Object {
      revoke();
      rethrow;
    } finally { _pending = false; }
  }

  @override
  Future<void> close() { _revoked = true; return super.close(); }
}
