import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/domain/usecase/usecase.dart';
import 'package:ottogo_fms_technician/domain/inventory.dart';
import 'package:ottogo_fms_technician/features/inventory/data/repositories/legacy_demo_inventory_reader.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/usecases/load_demo_inventory.dart';

final class _Repository implements InventoryRepository {
  _Repository(this.read);

  final Future<List<InventoryEntry>> Function() read;

  @override
  Future<List<InventoryEntry>> list() => read();

  @override
  Future<void> save(InventoryEntry entry) =>
      throw StateError('Synthetic read-only fixture.');
}

void main() {
  test('use case returns read-only successful collection', () async {
    final entries = <InventoryEntry>[];
    final useCase = LoadDemoInventory(
      LegacyDemoInventoryReader(_Repository(() async => entries)),
    );
    final result = await useCase(const NoParams());
    final values = (result as Ok<List<InventoryEntry>>).value;
    expect(values, isEmpty);
    expect(() => values.clear(), throwsUnsupportedError);
  });

  test('malformed persisted data maps to typed failure', () async {
    final reader = LegacyDemoInventoryReader(
      _Repository(() async => throw const FormatException('synthetic')),
    );
    final result = await reader.load();
    expect((result as Err<List<InventoryEntry>>).failure,
        const InvalidResponseFailure());
  });

  test('programming errors are not converted into expected failures', () async {
    final error = StateError('synthetic');
    final reader = LegacyDemoInventoryReader(
      _Repository(() async => throw error),
    );
    await expectLater(reader.load(), throwsA(same(error)));
  });
}
