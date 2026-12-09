import 'package:bloc/bloc.dart';

import '../../../../core/domain/failure/failure.dart';
import '../../../../core/domain/result/result.dart';
import '../../../../domain/vehicle.dart';
import '../../../../domain/vehicle_download.dart';
import '../../domain/vehicle_browser_source.dart';

final class VehicleBrowserState {
  const VehicleBrowserState({this.snapshot, this.lookup, this.selected,
    this.busy = false, this.failure});
  final VehicleSnapshot? snapshot;
  final Vehicle? lookup, selected;
  final bool busy;
  final Failure? failure;
}

/// One owner per route and exact workspace. A failed refresh clears the
/// snapshot; no stale fallback. The caller must revoke on session changes.
final class VehicleBrowserCubit extends Cubit<VehicleBrowserState> {
  VehicleBrowserCubit(this._source)
    : _workspace = _source.workspace, super(const VehicleBrowserState());
  final VehicleBrowserSource _source;
  final VehicleWorkspace _workspace;
  bool _revoked = false, _pending = false;

  bool get visible => !isClosed && !_revoked && _source.isCurrent &&
    _workspace.matches(_source.workspace);

  void revoke() {
    _revoked = true;
    if (!isClosed) emit(const VehicleBrowserState(failure: AuthorizationFailure()));
  }

  bool _begin(VehicleBrowserState next) {
    if (_pending || isClosed) return false;
    if (!visible) { revoke(); return false; }
    _pending = true;
    emit(next);
    return true;
  }

  bool _finish() {
    if (!visible) { revoke(); return false; }
    return true;
  }

  bool _valid(Vehicle vehicle) => _workspace.includes(vehicle) &&
    vehicle.id.trim().isNotEmpty && vehicle.meter.vehicleId == vehicle.id;

  Future<void> refresh() async {
    if (!_begin(const VehicleBrowserState(busy: true))) return;
    try {
      final result = await _source.list();
      if (!_finish()) return;
      switch (result) {
        case Ok<VehicleSnapshot>(:final value):
          if (!_workspace.matches(value.workspace) || !value.vehicles.every(_valid)) {
            revoke();
            return;
          }
          emit(VehicleBrowserState(snapshot: value));
        case Err<VehicleSnapshot>(:final failure):
          emit(VehicleBrowserState(failure: failure));
      }
    } on Object {
      revoke();
      rethrow;
    } finally { _pending = false; }
  }

  Future<void> lookupPlate(String plate) async {
    final query = plate.trim();
    final snapshot = state.snapshot;
    if (query.isEmpty || snapshot == null || _pending) return;
    // Local duplicates must remain visible for explicit selection; never
    // resolve ambiguity using a single server response.
    if (localPlateMatches(snapshot.vehicles, _workspace.organizationId, query).length > 1) {
      if (visible) emit(VehicleBrowserState(snapshot: snapshot, failure: const ConflictFailure()));
      return;
    }
    if (!_begin(VehicleBrowserState(snapshot: snapshot, busy: true))) return;
    try {
      final result = await _source.byPlate(query);
      if (!_finish()) return;
      switch (result) {
        case Ok<Vehicle>(:final value):
          if (!_valid(value) ||
              value.plateNumber?.trim().toUpperCase() != query.toUpperCase()) {
            revoke();
            return;
          }
          emit(VehicleBrowserState(snapshot: snapshot, lookup: value));
        case Err<Vehicle>(:final failure):
          emit(VehicleBrowserState(snapshot: snapshot, failure: failure));
      }
    } on Object {
      revoke();
      rethrow;
    } finally { _pending = false; }
  }

  Future<void> open(Vehicle expected) async {
    final snapshot = state.snapshot;
    final lookup = state.lookup;
    if (snapshot == null || (!identical(lookup, expected) &&
        !snapshot.vehicles.any((vehicle) => identical(vehicle, expected)))) return;
    if (!_begin(VehicleBrowserState(snapshot: snapshot, lookup: lookup, busy: true))) return;
    try {
      final result = await _source.detail(expected.id);
      if (!_finish()) return;
      switch (result) {
        case Ok<Vehicle>(:final value):
          if (!_valid(value) || value.id != expected.id) { revoke(); return; }
          emit(VehicleBrowserState(snapshot: snapshot, lookup: lookup, selected: value));
        case Err<Vehicle>(:final failure):
          emit(VehicleBrowserState(snapshot: snapshot, lookup: lookup, failure: failure));
      }
    } on Object {
      revoke();
      rethrow;
    } finally { _pending = false; }
  }

  void clearDetail() {
    if (_pending || !visible) return;
    emit(VehicleBrowserState(snapshot: state.snapshot, lookup: state.lookup));
  }

  void clearLookup() {
    if (_pending || !visible) return;
    emit(VehicleBrowserState(snapshot: state.snapshot));
  }

  @override
  Future<void> close() {
    _revoked = true;
    return super.close();
  }
}
