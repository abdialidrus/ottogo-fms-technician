import 'package:sqflite/sqflite.dart';

import '../../../../core/domain/failure/failure.dart';
import '../../../../core/domain/result/result.dart';
import '../../../../domain/inventory.dart';
import '../../domain/repositories/demo_inventory_reader.dart';

/// Transitional adapter over the existing synthetic database repository.
/// Do not use for live accounts or operational inventory.
final class LegacyDemoInventoryReader implements DemoInventoryReader {
  const LegacyDemoInventoryReader(this._repository);

  final InventoryRepository _repository;

  @override
  Future<Result<List<InventoryEntry>>> load() async {
    try {
      final entries = await _repository.list();
      return Result.ok(List<InventoryEntry>.unmodifiable(entries));
    } on DatabaseException {
      return const Result.error(StorageFailure());
    } on FormatException {
      return const Result.error(InvalidResponseFailure());
    }
  }
}
