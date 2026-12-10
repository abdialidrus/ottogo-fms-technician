import 'package:bloc/bloc.dart';

import '../../../../core/domain/failure/failure.dart';
import '../../../../core/domain/result/result.dart';
import '../../../../domain/fuel_calibration.dart';
import '../../../../domain/vehicle.dart';
import '../../../../domain/vehicle_download.dart';
import '../../domain/fuel_browser_source.dart';
import '../../domain/fuel_read_repository.dart';

final class FuelBrowserState {
  const FuelBrowserState({this.items = const [], this.selected,
    this.loaded = false, this.busy = false, this.failure});
  final List<FuelCalibration> items;
  final FuelCalibrationSnapshot? selected;
  final bool loaded, busy;
  final Failure? failure;
}

/// One exact vehicle and workspace; no stale fallback or auto selection.
final class FuelBrowserCubit extends Cubit<FuelBrowserState> {
  FuelBrowserCubit(this._source, this.vehicle)
    : _workspace = _source.workspace, super(const FuelBrowserState());
  final FuelBrowserSource _source;
  final Vehicle vehicle;
  final VehicleWorkspace _workspace;
  bool _pending = false, _revoked = false;
  bool get visible => !isClosed && !_revoked && _source.isCurrent &&
    _workspace.matches(_source.workspace) && _workspace.includes(vehicle);

  void revoke() {
    _revoked = true;
    if (!isClosed) emit(const FuelBrowserState(failure: AuthorizationFailure()));
  }
  bool _begin(FuelBrowserState next) {
    if (_pending || isClosed) return false;
    if (!visible) { revoke(); return false; }
    _pending = true;
    emit(next);
    return true;
  }
  bool _valid(FuelCalibration item) => item.id.trim().isNotEmpty &&
    item.vehicleId == vehicle.id && item.vehicle.id == vehicle.id &&
    item.vehicle.organizationId == _workspace.organizationId &&
    item.tankCapacityL.isFinite;
  Future<void> refresh() async {
    if (!_begin(const FuelBrowserState(busy: true))) return;
    try {
      final result = await _source.list(vehicle.id);
      if (!visible) { revoke(); return; }
      switch (result) {
        case Ok<List<FuelCalibration>>(:final value):
          if (!value.every(_valid) ||
              value.map((item) => item.id).toSet().length != value.length) {
            revoke(); return;
          }
          emit(FuelBrowserState(items: List.unmodifiable(value), loaded: true));
        case Err<List<FuelCalibration>>(:final failure):
          emit(FuelBrowserState(failure: failure));
      }
    } on Object { revoke(); rethrow; }
    finally { _pending = false; }
  }
  Future<void> open(FuelCalibration expected) async {
    final items = state.items;
    if (!state.loaded || !items.any((item) => identical(item, expected))) return;
    if (!_begin(FuelBrowserState(items: items, loaded: true, busy: true))) return;
    try {
      final result = await _source.snapshot(FuelSelection(
        vehicleId: vehicle.id, calibrationId: expected.id));
      if (!visible) { revoke(); return; }
      switch (result) {
        case Ok<FuelCalibrationSnapshot>(:final value):
          if (!_workspace.matches(value.workspace) || !_valid(value.calibration) ||
              value.calibration.id != expected.id ||
              value.points.any((point) => !point.mv.isFinite || !point.liters.isFinite)) {
            revoke(); return;
          }
          if (value.calibration.active != expected.active ||
              value.calibration.vehicle.active != expected.vehicle.active ||
              value.calibration.tankCapacityL != expected.tankCapacityL ||
              value.calibration.createdAt != expected.createdAt) {
            emit(const FuelBrowserState(failure: ConflictFailure()));
            return;
          }
          emit(FuelBrowserState(items: items, loaded: true, selected: value));
        case Err<FuelCalibrationSnapshot>(:final failure):
          emit(FuelBrowserState(items: items, loaded: true, failure: failure));
      }
    } on Object { revoke(); rethrow; }
    finally { _pending = false; }
  }
  void clearDetail() {
    if (_pending || !visible) return;
    emit(FuelBrowserState(items: state.items, loaded: state.loaded, failure: state.failure));
  }
  @override
  Future<void> close() { _revoked = true; return super.close(); }
}
