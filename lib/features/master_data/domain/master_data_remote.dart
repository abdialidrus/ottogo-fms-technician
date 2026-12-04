import '../../../core/domain/result/result.dart';
import '../../../domain/master_data.dart';

/// One explicitly bound scope. Scope identity is not authorization.
/// The session coordinator must supply and revoke this binding.
abstract interface class ScopedMasterDataRemote {
  MasterScope get scope;
  Future<Result<MasterPage<Organization>>> organizations(PageRequest query);
  Future<Result<Organization>> organization(String id);
  Future<Result<MasterPage<VehicleModel>>> vehicleModels(PageRequest query);
  Future<Result<MasterPage<VehicleType>>> vehicleTypes(PageRequest query);
  Future<Result<MasterPage<DataSource>>> dataSources(PageRequest query);
  Future<Result<DataSource>> dataSource(String id);
}
