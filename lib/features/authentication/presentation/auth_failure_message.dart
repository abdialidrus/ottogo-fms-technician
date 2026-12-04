import '../../../core/domain/failure/failure.dart';
import 'bloc/auth_state.dart';

String authFailureMessage(Failure failure, AuthAction? action) {
  if (action == AuthAction.logout) {
    return 'Sesi lokal ditutup, tetapi logout server atau penghapusan credential belum dapat dikonfirmasi.';
  }
  return switch (failure) {
    AuthenticationFailure() => action == AuthAction.login
        ? 'Login ditolak. Periksa email dan password.'
        : 'Sesi tidak berlaku. Silakan login kembali.',
    InactiveAccountFailure() => 'Akun atau organisasi tidak aktif.',
    AuthorizationFailure() => 'Akses ditolak.',
    RateLimitFailure() => 'Terlalu banyak request. Tunggu sebelum mencoba kembali.',
    NetworkFailure() || TimeoutFailure() => 'Koneksi gagal. Periksa jaringan dan coba kembali.',
    AuthServiceFailure() || ServerFailure() => 'Server belum dapat melayani request.',
    SecurityFailure() => 'Koneksi aman tidak dapat diverifikasi. Akses ditolak.',
    InvalidResponseFailure() => 'Respons tidak sesuai kontrak. Akses tidak dapat diverifikasi.',
    StorageFailure() => 'Penyimpanan credential gagal. Periksa konfigurasi perangkat.',
    ValidationFailure() => 'Email dan password wajib diisi.',
    _ => 'Request gagal. Coba kembali.',
  };
}
