import 'master_data.dart';
import 'vehicle_download.dart';

enum FuelFailureKind { invalidResponse, identityMismatch, scopeMismatch, badRequest, notFound, conflict }
class FuelFailure implements Exception {
  const FuelFailure(this.kind);
  final FuelFailureKind kind;
}

class CalibrationVehicleSummary {
  const CalibrationVehicleSummary({required this.id, required this.organizationId,
    required this.active, this.plateNumber, this.name});
  final String id, organizationId;
  final String? plateNumber, name;
  final bool active;
}

class FuelCalibrationPoint implements MasterRecord {
  const FuelCalibrationPoint({required this.id, required this.calibrationId,
    required this.mv, required this.liters, required this.active, required this.createdAt});
  @override
  final String id;
  final String calibrationId;
  final num mv;
  final double liters;
  final bool active;
  final DateTime createdAt;
  bool sameAs(FuelCalibrationPoint other) => id == other.id &&
    calibrationId == other.calibrationId && mv == other.mv &&
    liters == other.liters && active == other.active && createdAt == other.createdAt;
}

class FuelCalibration implements MasterRecord {
  FuelCalibration({required this.id, required this.vehicleId, required this.vehicle,
    required this.tankCapacityL, required this.active, required this.createdAt,
    required Iterable<FuelCalibrationPoint> points}) : points = List.unmodifiable(points) {
    if (vehicle.id != vehicleId || this.points.any((p) => p.calibrationId != id)) {
      throw const FuelFailure(FuelFailureKind.identityMismatch);
    }
    if (this.points.map((p) => p.id).toSet().length != this.points.length) {
      throw const FuelFailure(FuelFailureKind.invalidResponse);
    }
  }
  @override
  final String id;
  final String vehicleId;
  final CalibrationVehicleSummary vehicle;
  final double tankCapacityL;
  final bool active;
  final DateTime createdAt;
  /// Nested preview; completeness is not established by the examples.
  final List<FuelCalibrationPoint> points;
}

class FuelCalibrationQuery {
  FuelCalibrationQuery({required this.vehicleId, this.page = 1, this.limit = 50}) {
    if (vehicleId.trim().isEmpty || page < 1 || limit < 1) {
      throw ArgumentError('Invalid calibration query.');
    }
  }
  final String vehicleId;
  final int page, limit;
  Map<String,Object> toQuery() => {'vehicleId':vehicleId,'page':page,'limit':limit};
}

abstract interface class FuelCalibrationReadRemote {
  Future<MasterPage<FuelCalibration>> list(FuelCalibrationQuery query);
  Future<FuelCalibration> detail(String vehicleId, String calibrationId);
  Future<List<FuelCalibrationPoint>> points(String vehicleId, String calibrationId);
}

/// Scoped observation, not a server revision or proof of completeness.
class FuelCalibrationSnapshot {
  FuelCalibrationSnapshot({required this.workspace, required this.calibration,
    required Iterable<FuelCalibrationPoint> points, required this.fetchedAt})
    : points = List.unmodifiable(points) {
    if (calibration.vehicle.organizationId != workspace.organizationId) {
      throw const FuelFailure(FuelFailureKind.scopeMismatch);
    }
    if (this.points.any((p) => p.calibrationId != calibration.id)) {
      throw const FuelFailure(FuelFailureKind.identityMismatch);
    }
    if (this.points.map((p) => p.id).toSet().length != this.points.length) {
      throw const FuelFailure(FuelFailureKind.invalidResponse);
    }
  }
  final VehicleWorkspace workspace;
  final FuelCalibration calibration;
  final List<FuelCalibrationPoint> points;
  final DateTime fetchedAt;
  bool get completenessVerified => false;
}

/// Real implementation must be encrypted, session-bound and atomic.
abstract interface class FuelCalibrationStore {
  Future<FuelCalibrationSnapshot?> read(VehicleWorkspace workspace, String calibrationId);
  Future<void> replace(FuelCalibrationSnapshot snapshot);
}

/// Both fields are sent, as documented. No active flag or metadata mutation.
/// Finite values only; bounds are advisory pending backend rules.
class FuelPointMeasurement {
  FuelPointMeasurement({required this.mv, required this.liters}) {
    if (!mv.isFinite || !liters.isFinite) throw ArgumentError('Nonfinite measurement.');
  }
  final num mv;
  final double liters;
  Map<String,Object> toJson() => {'mv':mv,'liters':liters};
  bool matches(FuelCalibrationPoint p) => mv == p.mv && liters == p.liters;
}

class CreateFuelPointsRequest {
  CreateFuelPointsRequest(Iterable<FuelPointMeasurement> points) : points=List.unmodifiable(points) {
    if (this.points.isEmpty) throw ArgumentError('At least one point required.');
  }
  final List<FuelPointMeasurement> points;
  Map<String,Object> toJson() => {'points':points.map((p)=>p.toJson()).toList()};
}

class FuelPointDraft {
  FuelPointDraft({required this.localId, required this.measurement, this.existingPointId}) {
    if (localId.trim().isEmpty || (existingPointId != null && existingPointId!.trim().isEmpty)) {
      throw ArgumentError('Invalid draft identity.');
    }
  }
  final String localId;
  final String? existingPointId;
  final FuelPointMeasurement measurement;
}

/// Immutable local edits. No dispatch, no delete of a backend point, no implicit
/// activation. Original snapshot is kept for comparison and is never overwritten.
class FuelCalibrationDraft {
  FuelCalibrationDraft({required this.original, Iterable<FuelPointDraft> edits = const []})
    : edits = List.unmodifiable(edits) {
    final ids=<String>{}, targets=<String>{};
    for(final edit in this.edits) {
      if (!ids.add(edit.localId) || (edit.existingPointId != null &&
        (!targets.add(edit.existingPointId!) ||
          !original.points.any((p)=>p.id == edit.existingPointId && p.active)))) {
        throw ArgumentError('Invalid or duplicate edit target.');
      }
    }
    if (this.edits.isNotEmpty && (!original.calibration.active || !original.calibration.vehicle.active)) {
      throw ArgumentError('Inactive calibration or vehicle.');
    }
  }
  final FuelCalibrationSnapshot original;
  final List<FuelPointDraft> edits;
  FuelCalibrationDraft upsert(FuelPointDraft edit) => FuelCalibrationDraft(original:original,
    edits:[...edits.where((e)=>e.localId != edit.localId),edit]);
  FuelCalibrationDraft discardLocal(String localId) => FuelCalibrationDraft(original:original,
    edits:edits.where((e)=>e.localId != localId));
  List<FuelPointMeasurement> get additions => List.unmodifiable(edits.where((e)=>e.existingPointId == null).map((e)=>e.measurement));
  Map<String,FuelPointMeasurement> get corrections => Map.unmodifiable({
    for(final e in edits) if(e.existingPointId != null) e.existingPointId!:e.measurement,
  });
}

enum FuelDraftReview { scopeMismatch, changedMaster, changedPoints, manualReviewRequired }

/// Strict comparison detects observable changes, not concurrent writes after
/// the read. No result here authorizes sending a mutation.
FuelDraftReview reviewFuelDraft(FuelCalibrationDraft draft,FuelCalibrationSnapshot latest) {
  final old=draft.original, a=old.calibration,b=latest.calibration;
  if(!old.workspace.matches(latest.workspace) || a.id!=b.id || a.vehicleId!=b.vehicleId ||
    a.vehicle.organizationId!=b.vehicle.organizationId) return FuelDraftReview.scopeMismatch;
  if(!b.active || !b.vehicle.active || a.active!=b.active || a.vehicle.active!=b.vehicle.active ||
    a.tankCapacityL!=b.tankCapacityL || a.createdAt!=b.createdAt) return FuelDraftReview.changedMaster;
  final byId={for(final p in latest.points)p.id:p};
  if(old.points.length!=latest.points.length || old.points.any((p){
    final other=byId[p.id]; return other==null || !p.sameAs(other);
  })) return FuelDraftReview.changedPoints;
  return FuelDraftReview.manualReviewRequired;
}

/// Local quality warnings only, not the server algorithm or validation rules.
enum FuelDraftWarning { capacity, range, duplicateMv, direction }

List<FuelDraftWarning> fuelDraftWarningCodes(FuelCalibrationDraft draft) {
  final capacity=draft.original.calibration.tankCapacityL;
  final corrections=draft.corrections;
  final values=[
    for(final p in draft.original.points) if(p.active)
      corrections[p.id] ?? FuelPointMeasurement(mv:p.mv,liters:p.liters),
    ...draft.additions,
  ];
  final warnings=<FuelDraftWarning>[], seen=<num>{};
  if(!capacity.isFinite || capacity<=0) warnings.add(FuelDraftWarning.capacity);
  if(values.any((p)=>p.mv<0 || p.liters<0 || p.liters>capacity)) {
    warnings.add(FuelDraftWarning.range);
  }
  if(values.any((p)=>!seen.add(p.mv))) warnings.add(FuelDraftWarning.duplicateMv);
  final ordered=[...values]..sort((a,b)=>a.mv.compareTo(b.mv));
  var up=false, down=false;
  for(var i=1;i<ordered.length;i++) {
    up=up || ordered[i].liters>ordered[i-1].liters;
    down=down || ordered[i].liters<ordered[i-1].liters;
  }
  if(up && down) warnings.add(FuelDraftWarning.direction);
  return List.unmodifiable(warnings);
}

/// Compatibility with existing domain contract tests.
List<String> fuelDraftWarnings(FuelCalibrationDraft draft) => List.unmodifiable(
  fuelDraftWarningCodes(draft).map((warning) => switch (warning) {
    FuelDraftWarning.capacity => 'Kapasitas tangki perlu diperiksa.',
    FuelDraftWarning.range => 'Nilai negatif atau volume di luar kapasitas; periksa pengukuran.',
    FuelDraftWarning.duplicateMv => 'Ada nilai mV duplikat; periksa pengukuran.',
    FuelDraftWarning.direction => 'Arah perubahan volume tidak konsisten; periksa titik.',
  }),
);
