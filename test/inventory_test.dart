import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/inventory.dart';

void main() {
  test('demo normalization is stable without changing original identifier', () {
    final entry = InventoryEntry(id: 'example', kind: InventoryKind.device,
      identifier: ' gps-example ', site: ' site example ', label: '',
      updatedAt: DateTime.utc(2026));
    expect(entry.normalizedIdentifier, 'GPS-EXAMPLE');
    expect(entry.normalizedSite, 'SITE EXAMPLE');
    expect(entry.identifier, ' gps-example ');
  });
}
