import 'package:bloc/bloc.dart';

import '../../../../core/domain/failure/failure.dart';
import '../../../../core/domain/result/result.dart';
import '../../../../domain/gps_device.dart';
import '../../../scanner/domain/scan_resolution.dart';
import '../../domain/gps_browser_source.dart';

final class GpsBrowserState {
  const GpsBrowserState({this.snapshot, this.selected, this.exactId,
    this.busy = false, this.failure});
  final GpsBrowserSnapshot? snapshot;
  final GpsDevice? selected;
  final String? exactId;
  final bool busy;
  final Failure? failure;
}

/// Route-owned, exact scope; never selects a scan result automatically.
final class GpsBrowserCubit extends Cubit<GpsBrowserState> {
  GpsBrowserCubit(this._source)
    : _scope = _source.scope, super(const GpsBrowserState());
  final GpsBrowserSource _source;
  final DeviceScope _scope;
  bool _pending = false, _revoked = false;

  bool get visible => !isClosed && !_revoked && _source.isCurrent &&
    _scope.matches(_source.scope);

  void revoke() {
    _revoked = true;
    if (!isClosed) emit(const GpsBrowserState(failure: AuthorizationFailure()));
  }

  bool _begin(GpsBrowserState next) {
    if (_pending || isClosed) return false;
    if (!visible) { revoke(); return false; }
    _pending = true;
    emit(next);
    return true;
  }

  Future<void> refresh({String? initialScan}) async {
    final exact = initialScan == null ? state.exactId : normalizeScanInput(initialScan);
    if (!_begin(GpsBrowserState(busy: true, exactId: exact))) return;
    try {
      final result = await _source.list();
      if (!visible) { revoke(); return; }
      switch (result) {
        case Ok<GpsBrowserSnapshot>(:final value):
          if (!_scope.matches(value.candidate.scope)) { revoke(); return; }
          emit(GpsBrowserState(snapshot: value, exactId: exact));
        case Err<GpsBrowserSnapshot>(:final failure):
          emit(GpsBrowserState(failure: failure, exactId: exact));
      }
    } on Object { revoke(); rethrow; }
    finally { _pending = false; }
  }

  void matchExternalId(String raw) {
    if (_pending || !visible || state.snapshot == null) return;
    final id = normalizeScanInput(raw);
    if (id == null) return;
    emit(GpsBrowserState(snapshot: state.snapshot, exactId: id));
  }

  void clearMatch() {
    if (_pending || !visible) return;
    emit(GpsBrowserState(snapshot: state.snapshot));
  }

  Future<void> open(GpsDevice expected) async {
    final snapshot = state.snapshot;
    final exact = state.exactId;
    if (snapshot == null ||
        !snapshot.candidate.devices.any((d) => identical(d, expected))) return;
    if (exact != null && expected.externalId != exact) return;
    if (!_begin(GpsBrowserState(snapshot: snapshot, exactId: exact, busy: true))) return;
    try {
      final result = await _source.detail(expected.id);
      if (!visible) { revoke(); return; }
      switch (result) {
        case Ok<GpsDevice>(:final value):
          if (!_scope.includes(value) || value.id != expected.id ||
              value.externalId != expected.externalId) { revoke(); return; }
          emit(GpsBrowserState(snapshot: snapshot, exactId: exact, selected: value));
        case Err<GpsDevice>(:final failure):
          emit(GpsBrowserState(snapshot: snapshot, exactId: exact, failure: failure));
      }
    } on Object { revoke(); rethrow; }
    finally { _pending = false; }
  }

  void clearDetail() {
    if (_pending || !visible) return;
    emit(GpsBrowserState(snapshot: state.snapshot, exactId: state.exactId));
  }

  @override
  Future<void> close() { _revoked = true; return super.close(); }
}
