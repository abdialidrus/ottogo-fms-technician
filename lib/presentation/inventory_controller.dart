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

  Future<String?> save(InventoryEntry entry) async {
    if (entry.kind == InventoryKind.vehicle) return 'Master kendaraan hanya baca.';
    if (busy) return 'Penyimpanan sedang berjalan.';
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _repository.save(entry);
      try {
        await _reload();
      } catch (_) {
        error = 'Tersimpan, tetapi daftar gagal dimuat. Muat ulang.';
      }
      return null;
    } on DuplicateInventoryIdentifier {
      return 'Identitas sudah ada untuk jenis dan site contoh tersebut.';
    } catch (_) {
      return 'Data lokal belum tersimpan. Coba lagi.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}
