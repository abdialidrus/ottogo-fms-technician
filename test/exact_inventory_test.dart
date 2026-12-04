import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/inventory.dart';

InventoryEntry entry(String id, String identifier, String site, InventoryKind kind) =>
  InventoryEntry(id: id, identifier: identifier, site: site, kind: kind,
    label: '', updatedAt: DateTime.utc(2026));

void main() {
  test('exact matching excludes prefix and vehicles, preserves ambiguity', () {
    final entries = [
      entry('a', 'GPS-1', 'A', InventoryKind.device),
      entry('b', 'GPS-1', 'B', InventoryKind.device),
      entry('c', 'GPS-10', 'A', InventoryKind.device),
      entry('d', 'GPS-1', 'A', InventoryKind.vehicle),
    ];
    expect(exactDeviceMatches(entries, ' gps-1 ').map((e) => e.id), ['a', 'b']);
    expect(exactDeviceMatches(entries, 'GPS'), isEmpty);
    expect(exactDeviceMatches(entries, '  '), isEmpty);
  });
}
