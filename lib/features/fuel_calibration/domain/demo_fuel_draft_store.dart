import '../../../core/domain/result/result.dart';
import '../../../domain/fuel_calibration.dart';

/// Explicit synthetic preview only. Not an operational cache or sync queue.
abstract interface class DemoFuelDraftStore {
  Future<Result<FuelCalibrationDraft>> read(FuelCalibrationSnapshot original);

  /// Atomically replace proposals only when the persisted proposals and
  /// immutable fixture baseline still match [expected].
  Future<Result<void>> save(
    FuelCalibrationDraft expected,
    FuelCalibrationDraft next,
  );
}
