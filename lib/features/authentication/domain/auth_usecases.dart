import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import '../../../domain/auth.dart';
import 'auth_repository.dart';

final class InitializeAuth implements UseCase<void, NoParams> {
  const InitializeAuth(this._repository);
  final AuthRepository _repository;
  @override
  Future<Result<void>> call(NoParams params) => _repository.initialize();
}

final class Login implements UseCase<AccountProfile, LoginParams> {
  const Login(this._repository);
  final AuthRepository _repository;
  @override
  Future<Result<AccountProfile>> call(LoginParams params) =>
      _repository.login(params);
}

final class GetProfile implements UseCase<AccountProfile, NoParams> {
  const GetProfile(this._repository);
  final AuthRepository _repository;
  @override
  Future<Result<AccountProfile>> call(NoParams params) => _repository.refresh();
}

final class Logout implements UseCase<void, NoParams> {
  const Logout(this._repository);
  final AuthRepository _repository;
  @override
  Future<Result<void>> call(NoParams params) => _repository.logout();
}
