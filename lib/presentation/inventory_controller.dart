import 'package:flutter/foundation.dart';
import '../domain/inventory.dart';

class InventoryController extends ChangeNotifier {
  InventoryController(this._repository);
  final InventoryRepository _repository;
  List<InventoryEntry> entries = const [];
  bool busy = false;
  bool loaded = false;
  String? error;

  Future<void> _reload() async {
    entries = List.unmodifiable(await _repository.list());
    loaded = true;
  }

  Future<void> refresh() async {
    if (busy) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _reload();
    } catch (_) {
      error = 'Inventory lokal tidak dapat dimuat.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

}
