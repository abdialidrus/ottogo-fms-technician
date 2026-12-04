import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_config.dart';
import '../../../data/master_data_contract.dart';
import '../../../domain/master_data.dart';
import '../domain/master_data_remote.dart';
import '../domain/master_data_repository.dart';

/// Read-only, unregistered adapter. Session owner must guarantee that the
/// token supplier belongs to this scope and epoch. Never use preview tokens.
/// The scope origin must equal the canonical HTTPS origin of ApiClient.
final class GuardedMasterDataRemote implements ScopedMasterDataRemote {
  GuardedMasterDataRemote({
    required ApiClient client,
    required this.scope,
    required String? Function() token,
    required bool Function() isScopeCurrent,
  }) : _client = client, _token = token,
       _isScopeCurrent = isScopeCurrent {
    if (scope.origin != client.origin) {
      throw ArgumentError('Master scope and API origin mismatch.');
    }
  }

  final ApiClient _client;
  @override
  final MasterScope scope;
  final String? Function() _token;
  final bool Function() _isScopeCurrent;

  Future<Result<T>> _get<T>(
    String path, T Function(Object?) decode, {Map<String, Object>? query}
  ) async {
    if (!_isScopeCurrent()) {
      return const Result.error(AuthorizationFailure());
    }
    final token = _token();
    if (token == null || token.isEmpty) {
      return const Result.error(AuthenticationFailure());
    }
    if (!isValidBearerToken(token)) {
      return const Result.error(SecurityFailure());
    }
    final result = await _client.request<T>(
      method: ApiMethod.get, path: path, query: query,
      bearerToken: token, decode: decode,
    );
    if (!_isScopeCurrent()) {
      return const Result.error(AuthorizationFailure());
    }
    return result;
  }

  Future<Result<T>> _parsed<T>(Future<Result<T>> Function() request) async {
    try {
      return await request();
    } on MasterFailure catch (failure) {
      return Result.error(mapMasterFailure(failure));
    }
  }

  Future<Result<MasterPage<T>>> _list<T extends MasterRecord>(
    String path, PageRequest q, T Function(Object?) parse, {
    required Set<String> sortFields, required bool supportsActive,
    required bool nested,
  }) async {
    final Map<String, Object> query;
    try {
      query = q.toQuery(sortFields: sortFields, supportsActive: supportsActive);
    } on ArgumentError {
      return const Result.error(InvalidOperationFailure());
    }
    return _parsed(() => _get(
      path, (body) => parseMasterPage(body, q, parse, nested: nested),
      query: query,
    ));
  }

  Future<Result<T>> _detail<T>(
    String path, String id, T Function(Object?, String) decode,
  ) async {
    final match = RegExp(r'^[A-Za-z0-9_~.\-]+$').firstMatch(id);
    if (match == null || match.end != id.length || id == '.' || id == '..') {
      return const Result.error(InvalidOperationFailure());
    }
    return _parsed(() => _get('$path/$id', (body) => decode(body, id)));
  }

  @override
  Future<Result<MasterPage<Organization>>> organizations(PageRequest q) =>
      _list('organizations', q, parseOrganization,
        sortFields: {'created_at', 'name', 'code', 'active'},
        supportsActive: false, nested: true);

  @override
  Future<Result<Organization>> organization(String id) =>
      _detail('organizations', id, parseOrganizationDetail);

  @override
  Future<Result<MasterPage<VehicleModel>>> vehicleModels(PageRequest q) =>
      _list('vehicle-models', q, parseVehicleModel,
        sortFields: {'created_at', 'brand', 'model', 'tank_capacity_l', 'active'},
        supportsActive: true, nested: true);

  @override
  Future<Result<MasterPage<VehicleType>>> vehicleTypes(PageRequest q) =>
      _list('vehicle-types', q, parseVehicleType,
        sortFields: {'created_at', 'code', 'name', 'active'},
        supportsActive: true, nested: true);

  @override
  Future<Result<MasterPage<DataSource>>> dataSources(PageRequest q) =>
      _list('data-sources', q, parseDataSource,
        sortFields: {'created_at', 'name', 'code', 'type'},
        supportsActive: false, nested: false);

  @override
  Future<Result<DataSource>> dataSource(String id) =>
      _detail('data-sources', id, parseDataSourceDetail);
}
