import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import '../../../domain/fuel_calibration.dart';

sealed class FuelDraftChange {
  const FuelDraftChange();
}

final class UpsertFuelPoint extends FuelDraftChange {
  const UpsertFuelPoint(this.point);
  final FuelPointDraft point;
}

final class DiscardFuelEdit extends FuelDraftChange {
  const DiscardFuelEdit(this.localId);
  final String localId;
}

final class ChangeFuelDraftParams {
  const ChangeFuelDraftParams({required this.draft, required this.change});
  final FuelCalibrationDraft draft;
  final FuelDraftChange change;
}

/// Local-only edits. A local ID cannot be repurposed to a different backend
/// target. Discard removes only the draft edit, never an original point.
final class ChangeFuelDraft implements UseCase<FuelCalibrationDraft, ChangeFuelDraftParams> {
  const ChangeFuelDraft();

  @override
  Future<Result<FuelCalibrationDraft>> call(ChangeFuelDraftParams params) async {
    final draft = params.draft;
    if (!draft.original.calibration.active ||
        !draft.original.calibration.vehicle.active) {
      return const Result.error(InvalidOperationFailure());
    }
    try {
      switch (params.change) {
        case UpsertFuelPoint(:final point):
          for (final edit in draft.edits) {
            if (edit.localId == point.localId &&
                edit.existingPointId != point.existingPointId) {
              return const Result.error(ConflictFailure());
            }
          }
          return Result.ok(draft.upsert(point));
        case DiscardFuelEdit(:final localId):
          if (!draft.edits.any((e) => e.localId == localId)) {
            return const Result.error(InvalidOperationFailure());
          }
          return Result.ok(draft.discardLocal(localId));
      }
    } on ArgumentError {
      return Result.error(ValidationFailure({'point': ['invalid']}));
    }
  }
}
