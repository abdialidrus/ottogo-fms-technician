import 'package:bloc/bloc.dart';

import '../../../../core/domain/result/result.dart';
import '../../../../domain/device_assignment.dart';
import '../../../../domain/vehicle.dart';
import '../../../meter_calibration/domain/meter_intent.dart';
import '../../../meter_calibration/domain/meter_intent_usecases.dart';
import '../../data/demo_vehicle_operations.dart';
import '../../domain/assignment_intent_usecases.dart';

sealed class DemoVehicleNote {
  const DemoVehicleNote();
  String get vehicleId;
}
final class DemoAssignmentNote extends DemoVehicleNote {
  const DemoAssignmentNote(this.intent, this.review);
  final AssignmentIntent intent;
  final AssignmentReview review;
  @override
  String get vehicleId => intent.vehicleId;
}
final class DemoMeterNote extends DemoVehicleNote {
  const DemoMeterNote(this.intent, this.review);
  final CalibrationIntent intent;
  final MeterIntentReview review;
  @override
  String get vehicleId => intent.vehicleId;
}

final class DemoMeterUpdateNote extends DemoVehicleNote {
  const DemoMeterUpdateNote(this.intent, this.review);
  final MeterUpdateIntent intent;
  final MeterIntentReview review;
  @override
  String get vehicleId => intent.vehicleId;
}

final class DemoVehicleOperationsState {
  DemoVehicleOperationsState({required this.selected,
    Iterable<DemoVehicleNote> notes = const [], this.busy = false,
    this.failed = false}) : notes = List.unmodifiable(notes);
  final Vehicle selected;
  final List<DemoVehicleNote> notes;
  final bool busy, failed;
}

/// Route-owned temporary documentation only; no dispatch, baseline changes,
/// outbox bridge, durable write or actual entitlement.
final class DemoVehicleOperationsCubit extends Cubit<DemoVehicleOperationsState> {
  DemoVehicleOperationsCubit(this.catalog, {String? initialVehicleId})
    : super(DemoVehicleOperationsState(selected: initialVehicleId == null
        ? catalog.vehicles.first : catalog.vehicleById(initialVehicleId)));
  final DemoVehicleOperations catalog;
  static const maxNotes = 100;

  void select(String id) {
    if (state.busy || isClosed) return;
    for (final vehicle in catalog.vehicles) {
      if (vehicle.id == id) {
        emit(DemoVehicleOperationsState(selected: vehicle, notes: state.notes));
        return;
      }
    }
  }

  bool _begin(Vehicle expected) {
    if (isClosed || state.busy || !identical(state.selected, expected)) return false;
    if (state.notes.length >= maxNotes) {
      emit(DemoVehicleOperationsState(selected: expected, notes: state.notes, failed: true));
      return false;
    }
    emit(DemoVehicleOperationsState(selected: expected, notes: state.notes, busy: true));
    return true;
  }

  bool _finish(Vehicle expected, DemoVehicleNote? note) {
    if (isClosed || !identical(state.selected, expected)) return false;
    emit(DemoVehicleOperationsState(selected: expected,
      notes: note == null ? state.notes : [...state.notes, note],
      failed: note == null));
    return note != null;
  }

  Future<bool> recordAssignment(Vehicle expected, AssignmentKind kind, {String? proposedId}) async {
    final needsDevice = kind == AssignmentKind.attach || kind == AssignmentKind.replace;
    if (needsDevice ? !DemoVehicleOperations.proposalIds.contains(proposedId)
      : proposedId != null) return false;
    if (!_begin(expected)) return false;
    final result = await const RecordAssignmentIntent()(RecordAssignmentParams(
      workspace: catalog.workspace, observedVehicle: expected,
      kind: kind, recordedAt: DateTime.now().toUtc(),
      newDeviceId: proposedId,
    ));
    if (isClosed) return false;
    if (result is! Ok<AssignmentIntent>) return _finish(expected, null);
    final intent = result.value;
    final review = await const ReviewAssignmentIntent()(ReviewAssignmentParams(
      intent: intent, workspace: catalog.workspace, observedVehicle: expected));
    return _finish(expected, review is Ok<AssignmentReview>
      ? DemoAssignmentNote(intent, review.value) : null);
  }

  Future<bool> recordMeterUpdate(Vehicle expected, MeterUpdateRequest proposal) async {
    if (!_begin(expected)) return false;
    final result = await const RecordMeterUpdateIntent()(RecordMeterUpdateParams(
      context: MeterIntentContext(workspace: catalog.workspace, vehicle: expected,
        meter: expected.meter, recordedAt: DateTime.now().toUtc()),
      proposal: proposal));
    if (isClosed) return false;
    if (result is! Ok<MeterUpdateIntent>) return _finish(expected, null);
    final intent = result.value;
    return _finish(expected, DemoMeterUpdateNote(intent, reviewMeterIntent(
      intent: intent, workspace: catalog.workspace,
      vehicle: expected, meter: expected.meter)));
  }

  Future<bool> recordMeter(Vehicle expected, MeterKind kind, double value) async {
    if (!_begin(expected)) return false;
    final now = DateTime.now().toUtc();
    final result = await const RecordCalibrationIntent()(RecordCalibrationParams(
      context: MeterIntentContext(workspace: catalog.workspace, vehicle: expected,
        meter: expected.meter, recordedAt: now),
      kind: kind, value: value, measuredAt: now));
    if (isClosed) return false;
    if (result is! Ok<CalibrationIntent>) return _finish(expected, null);
    final intent = result.value;
    return _finish(expected, DemoMeterNote(intent, reviewMeterIntent(
      intent: intent, workspace: catalog.workspace,
      vehicle: expected, meter: expected.meter)));
  }
}
