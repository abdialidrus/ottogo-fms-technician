import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import 'demo_work_repository.dart';

final class LoadDemoWork implements UseCase<DemoWorkSnapshot, NoParams> {
  const LoadDemoWork(this._repository);
  final DemoWorkRepository _repository;

  @override
  Future<Result<DemoWorkSnapshot>> call(NoParams params) => _repository.load();
}

final class SaveDemoWork implements UseCase<LocalWorkReceipt, SaveDemoWorkParams> {
  const SaveDemoWork(this._repository);
  final DemoWorkRepository _repository;

  @override
  Future<Result<LocalWorkReceipt>> call(SaveDemoWorkParams params) =>
      _repository.save(params);
}
