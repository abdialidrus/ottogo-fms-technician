import 'package:dio/dio.dart';
import '../domain/master_data.dart';
import 'dio_auth_gateway.dart' show mapAuthFailure;
import 'master_data_contract.dart';

/// Read-only adapter; caller must supply an authorized, current session token.
/// Construct with the same hardened HTTPS client as auth. Not wired to demo.
class DioMasterDataRemote implements MasterDataRemote {
  DioMasterDataRemote(this._dio, {required this.token});
  final Dio _dio;
  final String Function() token;

  Future<Object?> _get(String path, [Map<String, Object>? query]) async {
    try {
      final value = token();
      if (value.trim().isEmpty) throw StateError('No authorized session.');
      final response = await _dio.get(path, queryParameters: query,
        options: Options(headers: {'Authorization': 'Bearer $value'}));
      return response.data;
    } on DioException catch (e) {
      // Typed sanitized failure; no raw HTTP exceptions or bodies escape.
      throw mapAuthFailure(e, login: false);
    }
  }
  String _segment(String id) {
    if (id.trim().isEmpty || id == '.' || id == '..' || id.contains('/') || id.contains('\\')) {
      throw ArgumentError('Invalid record identifier.');
    }
    return Uri.encodeComponent(id);
  }

  @override
  Future<MasterPage<Organization>> organizations(PageRequest q) async => parseMasterPage(
    await _get('/api/organizations', q.toQuery(sortFields: {'created_at','name','code','active'}, supportsActive: false)),
    q, parseOrganization, nested: true);

  @override
  Future<Organization> organization(String id) async =>
    parseOrganizationDetail(await _get('/api/organizations/${_segment(id)}'), id);

  @override
  Future<MasterPage<VehicleModel>> vehicleModels(PageRequest q) async => parseMasterPage(
    await _get('/api/vehicle-models', q.toQuery(sortFields: {'created_at','brand','model','tank_capacity_l','active'}, supportsActive: true)),
    q, parseVehicleModel, nested: true);

  @override
  Future<MasterPage<VehicleType>> vehicleTypes(PageRequest q) async => parseMasterPage(
    await _get('/api/vehicle-types', q.toQuery(sortFields: {'created_at','code','name','active'}, supportsActive: true)),
    q, parseVehicleType, nested: true);

  @override
  Future<MasterPage<DataSource>> dataSources(PageRequest q) async => parseMasterPage(
    await _get('/api/data-sources', q.toQuery(sortFields: {'created_at','name','code','type'}, supportsActive: false)),
    q, parseDataSource, nested: false);

  @override
  Future<DataSource> dataSource(String id) async =>
    parseDataSourceDetail(await _get('/api/data-sources/${_segment(id)}'), id);
}
