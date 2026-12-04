import '../../../../core/domain/result/result.dart';
import '../../../../core/domain/usecase/usecase.dart';
import '../../../../domain/inventory.dart';
import '../repositories/demo_inventory_reader.dart';

/// The local demo read operation; no network or mutation capability.
final class LoadDemoInventory
    implements UseCase<List<InventoryEntry>, NoParams> {
  const LoadDemoInventory(this._reader);

  final DemoInventoryReader _reader;

  @override
  Future<Result<List<InventoryEntry>>> call(NoParams params) => _reader.load();
}
