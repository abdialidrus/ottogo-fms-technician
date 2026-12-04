import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/domain/inventory.dart';
import 'package:ottogo_fms_technician/features/scanner/domain/scan_resolution.dart';

InventoryEntry entry(String id, String label, String site,
  {InventoryKind kind = InventoryKind.device}) => InventoryEntry(
    id: id, kind: kind, identifier: label, site: site, label: 'Synthetic',
    updatedAt: DateTime.utc(2026));

void main() {
  test('capture collapses repeats but never chooses first of distinct values', () {
    expect(resolveCapture([null, '', ' GPS-1 ', 'GPS-1']).identifier, 'GPS-1');
    expect(resolveCapture(['GPS-1', 'GPS-2']).disposition, CaptureDisposition.ambiguous);
    expect(resolveCapture(['GPS-1', 'gps-1']).disposition, CaptureDisposition.ambiguous);
    expect(resolveCapture([null, '']).disposition, CaptureDisposition.empty);
  });
  test('control characters and overlong input rejected', () {
    for (final raw in ['GPS\n', 'GPS\u0000', 'GPS\u0085', List.filled(257, 'a').join(), ' ']) {
      expect(normalizeScanInput(raw), isNull);
      expect(resolveDemoScan(raw: raw, entries: [], canSelect: true), isA<Err<ScanResolution>>());
    }
    expect(resolveCapture(['GPS-1', 'GPS\n']).disposition, CaptureDisposition.invalid);
  });
  test('exact matching excludes prefix and vehicles and requires explicit ambiguous choice', () {
    final a = entry('a', 'GPS-1', 'A');
    final b = entry('b', 'gps-1', 'B');
    final result = (resolveDemoScan(raw: ' gps-1 ', entries: [a,b,
      entry('c','GPS-10','A'), entry('d','GPS-1','A',kind: InventoryKind.vehicle)],
      canSelect: true) as Ok<ScanResolution>).value;
    expect(result.kind, ScanMatchKind.ambiguous);
    expect(result.matches, [a,b]);
    expect(chooseDemoScan(result, manual: false), isA<Err<InventoryEntry?>>());
    expect((chooseDemoScan(result, manual: false, chosenId: 'b')
      as Ok<InventoryEntry?>).value, same(b));
    expect(chooseDemoScan(result, manual: false, chosenId: 'missing'),
      isA<Err<InventoryEntry?>>());
  });
  test('unique snapshot permits local reference, manual always returns null', () {
    final a = entry('a', 'GPS-1', 'A');
    final result = (resolveDemoScan(raw: 'GPS-1', entries: [a], canSelect: true)
      as Ok<ScanResolution>).value;
    expect((chooseDemoScan(result, manual: false) as Ok<InventoryEntry?>).value, same(a));
    expect((chooseDemoScan(result, manual: true) as Ok<InventoryEntry?>).value, isNull);
    expect(() => result.matches.clear(), throwsUnsupportedError);
  });
  test('stale snapshot and no match require explicit unverified manual choice', () {
    for (final available in [false, true]) {
      final result = (resolveDemoScan(raw: 'GPS-1',
        entries: available ? [] : [entry('a','GPS-1','A')], canSelect: available)
        as Ok<ScanResolution>).value;
      expect(result.kind, available ? ScanMatchKind.noMatch : ScanMatchKind.unavailable);
      expect(result.matches, isEmpty);
      expect(chooseDemoScan(result, manual: false), isA<Err<InventoryEntry?>>());
      expect((chooseDemoScan(result, manual: true) as Ok<InventoryEntry?>).value, isNull);
    }
  });
  test('duplicate inventory identity fails closed even if only one row matches', () {
    final result = (resolveDemoScan(raw: 'GPS-1',
      entries: [entry('a','GPS-1','A'), entry('a','GPS-2','B')],
      canSelect: true) as Ok<ScanResolution>).value;
    expect(result.kind, ScanMatchKind.inconsistent);
    expect(result.matches, isEmpty);
    expect(chooseDemoScan(result, manual: false), isA<Err<InventoryEntry?>>());
  });
}
