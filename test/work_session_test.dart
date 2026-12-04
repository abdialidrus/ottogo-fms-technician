import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/work_session.dart';

WorkSession calibration({List<CalibrationPoint> points = const [], double? capacity = 500}) =>
    WorkSession(id: 'synthetic-1', kind: WorkKind.calibration,
      createdAt: DateTime.utc(2026), updatedAt: DateTime.utc(2026),
      unit: 'UNIT-EXAMPLE', device: 'DEVICE-EXAMPLE', readingUnit: 'raw',
      tankCapacity: capacity, points: points);

void main() {
  test('valid local capture survives JSON mapping', () {
    final work = calibration(points: const [
      CalibrationPoint(volume: 0, reading: 100),
      CalibrationPoint(volume: 500, reading: 20),
    ]);
    expect(validateCompletion(work), isEmpty);
    final restored = WorkSession.fromJson(work.toJson());
    expect(restored.points.last.reading, 20);
    expect(restored.complete(DateTime.utc(2026, 2)).state, WorkState.completedLocally);
  });

  test('reject duplicate volumes and non-finite readings', () {
    expect(validateCompletion(calibration(points: const [
      CalibrationPoint(volume: 10, reading: 1),
      CalibrationPoint(volume: 10, reading: 2),
    ])), isNotEmpty);
    expect(validateCompletion(calibration(points: const [
      CalibrationPoint(volume: 10, reading: double.nan),
      CalibrationPoint(volume: 20, reading: 2),
    ])), isNotEmpty);
  });

  test('reject out-of-range volume', () {
    expect(validateCompletion(calibration(points: const [
      CalibrationPoint(volume: 0, reading: 1),
      CalibrationPoint(volume: 501, reading: 2),
    ])), isNotEmpty);
  });
}
