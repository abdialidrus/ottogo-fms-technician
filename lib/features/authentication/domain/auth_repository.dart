import '../../../core/domain/result/result.dart';
import '../../../domain/auth.dart';

/// Online preview only. The repository owns credentials and session invariants;
/// the Bloc owns the presentation snapshot. No credential read/restore API.
abstract interface class AuthRepository {
  AccountProfile? get profile;
  Future<Result<void>> initialize();
  Future<Result<AccountProfile>> login(LoginParams params);
  Future<Result<AccountProfile>> refresh();
  Future<Result<void>> logout();
  Future<void> close();
}

final class LoginParams {
  const LoginParams({required this.email, required this.password});
  final String email;
  final String password;

  @override
  String toString() => 'LoginParams(redacted)';
}
