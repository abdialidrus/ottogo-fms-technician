import '../../../core/domain/failure/failure.dart';

String workFailureMessage(Failure failure, {bool afterCommit = false}) {
  if (afterCommit) {
    return 'Data tersimpan, tetapi daftar gagal diperbarui. Muat ulang.';
  }
  return switch (failure) {
    ConflictFailure() =>
      'Draft telah berubah. Jangan timpa versi terbaru; buka kembali draft untuk review.',
    InvalidOperationFailure() =>
      'Operasi belum dapat dilakukan. Periksa revisi, referensi kendaraan/GPS, atau tunggu operasi lain selesai.',
    ValidationFailure() => 'Lengkapi pencatatan lokal sebelum menyelesaikan.',
    CancelledFailure() => 'Sesi pencatatan telah ditutup.',
    _ => 'Data lokal belum dapat dikonfirmasi. Muat ulang dan periksa sebelum mencoba lagi.',
  };
}
