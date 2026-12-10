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

/// Minimal local-only inventory of saved synthetic proposals. Not outbox rows,
/// eligibility, server observations, or evidence of delivery.
final class DemoFuelDraftSummary {
  const DemoFuelDraftSummary({
    required this.calibrationCount,
    required this.proposalCount,
  });

  final int calibrationCount;
  final int proposalCount;
}
