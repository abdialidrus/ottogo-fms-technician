import 'package:flutter/foundation.dart';
import '../domain/work_repository.dart';
import '../domain/work_session.dart';
import '../domain/inventory.dart';

class WorkController extends ChangeNotifier {
  WorkController(this._repository);
  final WorkRepository _repository;
  List<WorkSession> sessions = const [];
  List<PendingOperation> pending = const [];
  bool busy = false;
  bool loaded = false;
  String? error;

  Future<void> _reload() async {
    final records = await _repository.list();
    final operations = await _repository.pending();
    sessions = List.unmodifiable(records);
    pending = List.unmodifiable(operations);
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
      error = 'Data lokal tidak dapat dibaca. Coba lagi.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// A successful write is distinct from a subsequent list refresh failure.
  Future<bool> save(WorkSession session, {required bool complete}) async {
    if (busy) return false;
    busy = true;
    error = null;
    notifyListeners();
    try {
      if (complete) {
        await _repository.complete(session);
      } else {
        await _repository.saveDraft(session);
      }
      try {
        await _reload();
      } catch (_) {
        error = 'Data tersimpan, tetapi daftar gagal diperbarui. Muat ulang.';
      }
      return true;
    } on DraftRevisionConflict {
      error = 'Draft telah berubah. Jangan timpa versi terbaru; buka kembali draft untuk review.';
      return false;
    } on StaleInventoryReference {
      error = 'Referensi inventory berubah. Pilih ulang kendaraan/GPS sebelum menyelesaikan.';
      return false;
    } catch (_) {
      error = 'Penyimpanan lokal gagal. Perubahan belum dikonfirmasi.';
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}
