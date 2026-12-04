import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/work_session.dart';

WorkSession installation({Set<String> checked = const {}, int revision = 0,
  InventoryReference? vehicle, InventoryReference? device}) => WorkSession(
    id: 'demo', kind: WorkKind.installation, createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026), unit: 'UNIT-A', device: 'GPS-A',
    notes: 'Documented', placement: 'Example', configurationNotes: 'Example',
    structured: true, checkedItems: checked, revision: revision,
    vehicleReference: vehicle, deviceReference: device);

void main() {
  test('structured installation requires documentation checklist', () {
    expect(validateCompletion(installation()), isNotEmpty);
    expect(validateCompletion(installation(checked: installationChecklist.keys.toSet())), isEmpty);
  });
  test('revision and structured data survive completion and JSON roundtrip', () {
    final s = installation(checked: installationChecklist.keys.toSet(), revision: 3);
    final result = WorkSession.fromJson(s.complete(DateTime.utc(2026, 2)).withRevision(4).toJson());
    expect(result.revision, 4);
    expect(result.checkedItems, s.checkedItems);
    expect(result.state, WorkState.completedLocally);
  });
  test('reject inconsistent site snapshots', () {
    final s = installation(checked: installationChecklist.keys.toSet(),
      vehicle: const InventoryReference(id: 'v', identifier: 'UNIT-A', site: 'A'),
      device: const InventoryReference(id: 'd', identifier: 'GPS-A', site: 'B'));
    expect(validateCompletion(s), isNotEmpty);
  });
  test('legacy records default to revision zero without losing notes', () {
    final data = installation().toJson()..remove('revision')..remove('structured')..remove('checkedItems');
    final s = WorkSession.fromJson(data);
    expect(s.revision, 0);
    expect(s.structured, false);
    expect(s.notes, 'Documented');
  });
  test('unfinished raw calibration input survives serialization', () {
    final s = WorkSession(id: 'demo', kind: WorkKind.calibration,
      createdAt: DateTime.utc(2026), updatedAt: DateTime.utc(2026),
      rawCapacity: '50,', pendingVolume: '10', pendingReading: '-');
    final restored = WorkSession.fromJson(s.toJson());
    expect(restored.rawCapacity, '50,');
    expect(restored.pendingReading, '-');
    expect(validateCompletion(restored), isNotEmpty);
  });
}
