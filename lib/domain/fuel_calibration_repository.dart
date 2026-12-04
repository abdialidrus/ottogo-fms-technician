import 'fuel_calibration.dart';
import 'master_download.dart';
import 'vehicle_download.dart';

class FuelCalibrationRepository {
  FuelCalibrationRepository({required this.remote,required this.store,required this.workspace,
    required this.isScopeCurrent,required this.clock});
  final FuelCalibrationReadRemote remote;
  final FuelCalibrationStore store;
  final VehicleWorkspace workspace;
  final bool Function() isScopeCurrent;
  final DateTime Function() clock;
  bool _refreshing=false;
  void _guard() {
    if(!isScopeCurrent()) throw const FuelFailure(FuelFailureKind.scopeMismatch);
  }
  Future<List<FuelCalibration>> listForVehicle(String vehicleId) =>
    downloadMasterPages<FuelCalibration>((page) async {
      _guard();
      final r=await remote.list(FuelCalibrationQuery(vehicleId:vehicleId,page:page.page,limit:page.limit));
      _guard();
      if(r.items.any((c)=>c.vehicleId!=vehicleId || c.vehicle.organizationId!=workspace.organizationId)) {
        throw const FuelFailure(FuelFailureKind.scopeMismatch);
      }
      return r;
    },pageSize:50);

  Future<FuelCalibrationSnapshot?> readLocal(String calibrationId) async {
    _guard();
    final s=await store.read(workspace,calibrationId);
    _guard();
    if(s!=null && (!s.workspace.matches(workspace) || s.calibration.id!=calibrationId)) {
      throw const FuelFailure(FuelFailureKind.scopeMismatch);
    }
    return s;
  }

  Future<FuelCalibrationSnapshot> refresh(String vehicleId,String calibrationId) async {
    _guard();
    if(_refreshing) throw StateError('Calibration refresh already running.');
    _refreshing=true;
    try {
      final master=await remote.detail(vehicleId,calibrationId);
      _guard();
      if(master.id!=calibrationId || master.vehicleId!=vehicleId ||
        master.vehicle.organizationId!=workspace.organizationId) {
        throw const FuelFailure(FuelFailureKind.scopeMismatch);
      }
      final points=await remote.points(vehicleId,calibrationId);
      _guard();
      final s=FuelCalibrationSnapshot(workspace:workspace,calibration:master,points:points,fetchedAt:clock().toUtc());
      // No partial publication; the injected store must enforce atomic,
      // session-bound replacement. Dedicated points completeness unverified.
      await store.replace(s);
      _guard();
      return s;
    } finally { _refreshing=false; }
  }
}
