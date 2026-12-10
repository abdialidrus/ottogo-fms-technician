import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/data/sqlite_work_repository.dart';
import 'package:ottogo_fms_technician/domain/fuel_calibration.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/demo_fuel_draft_store.dart';
import 'package:ottogo_fms_technician/features/device_assignment/data/demo_vehicle_operations.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/data/demo_fuel_snapshot.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('demo draft survives reopen without outbox or original mutation',
    (_) async {
      final path = p.join(await getDatabasesPath(),
        'fuel-draft-test-${const Uuid().v4()}.db');
      SqliteWorkRepository? repo;
      try {
        final catalog = DemoVehicleOperations();
        final original = demoFuelSnapshot(catalog.workspace, catalog.vehicles.first);
        final other = demoFuelSnapshot(catalog.workspace, catalog.vehicles.last);
        final first = await SqliteWorkRepository.openDemo(databasePath: path);
        repo = first;
        final store = first.demoFuelDrafts;
        final empty = (await store.read(original) as Ok<FuelCalibrationDraft>).value;
        final target = original.points.first;
        final next = empty.upsert(FuelPointDraft(localId: 'edit-a',
          existingPointId: target.id,
          measurement: FuelPointMeasurement(mv: target.mv, liters: 10)));
        expect(await store.save(empty, next), isA<Ok<void>>());
        final stale = await store.save(empty, empty.upsert(FuelPointDraft(
          localId: 'edit-b', measurement: FuelPointMeasurement(mv: 123, liters: 2))));
        expect((stale as Err<void>).failure, const ConflictFailure());
        expect(await first.pending(), isEmpty);
        final snapshot = await first.readDemoSnapshot();
        final summary = snapshot.fuelDrafts as Ok<DemoFuelDraftSummary>;
        expect(summary.value.calibrationCount, 1);
        expect(summary.value.proposalCount, 1);
        expect(snapshot.pending, isEmpty);
        await first.close();
        repo = null;
        final reopened = await SqliteWorkRepository.openDemo(databasePath: path);
        repo = reopened;
        final reopenedStore = reopened.demoFuelDrafts;
        final restored = (await reopenedStore.read(original) as Ok<FuelCalibrationDraft>).value;
        expect(restored.corrections[target.id]?.liters, 10);
        expect(restored.original.points.first.liters, target.liters);
        expect((await reopenedStore.read(other) as Ok<FuelCalibrationDraft>).value.edits,
          isEmpty);
        expect(await reopenedStore.save(restored, restored.discardLocal('edit-a')),
          isA<Ok<void>>());
        expect((await reopenedStore.read(original) as Ok<FuelCalibrationDraft>).value.edits,
          isEmpty);
        expect(await reopened.pending(), isEmpty);
        final emptySummary = (await reopened.readDemoSnapshot()).fuelDrafts
          as Ok<DemoFuelDraftSummary>;
        expect(emptySummary.value.calibrationCount, 0);
        expect(emptySummary.value.proposalCount, 0);
      } finally {
        await repo?.close();
        await deleteDatabase(path);
      }
    });
}
