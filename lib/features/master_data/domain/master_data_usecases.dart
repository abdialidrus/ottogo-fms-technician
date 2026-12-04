import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import '../../../domain/master_data.dart';
import 'master_data_repository.dart';

final class StageMasterSnapshot implements UseCase<MasterSnapshot, NoParams> {
  const StageMasterSnapshot(this._repository);
  final ScopedMasterDataRepository _repository;

  @override
  Future<Result<MasterSnapshot>> call(NoParams params) =>
      _repository.stageSnapshot();
}

final class GetOrganization implements UseCase<Organization, String> {
  const GetOrganization(this._repository);
  final ScopedMasterDataRepository _repository;

  @override
  Future<Result<Organization>> call(String params) =>
      _repository.organization(params);
}

final class GetDataSource implements UseCase<DataSource, String> {
  const GetDataSource(this._repository);
  final ScopedMasterDataRepository _repository;

  @override
  Future<Result<DataSource>> call(String params) =>
      _repository.dataSource(params);
}
