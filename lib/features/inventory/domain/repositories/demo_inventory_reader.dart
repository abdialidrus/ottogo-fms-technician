import '../../../../core/domain/result/result.dart';
import '../../../../domain/inventory.dart';

/// Read-only synthetic inventory. Not an authoritative FMS inventory source.
abstract interface class DemoInventoryReader {
  Future<Result<List<InventoryEntry>>> load();
}
