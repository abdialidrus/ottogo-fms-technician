import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/network/api_client.dart';
import 'package:ottogo_fms_technician/core/network/api_config.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/features/master_data/data/guarded_master_data_remote.dart';

final class _Adapter implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  Object? body;
  int status = 200;
  void Function()? beforeReply;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream,
      Future<void>? cancelFuture) async {
    calls.add(options);
    beforeReply?.call();
    return ResponseBody.fromString(jsonEncode(body), status,
      headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

const org = {'id': 'org', 'name': 'Example', 'code': 'EX', 'active': true};
const model = {'id': 'model', 'brand': 'Example', 'model': 'M', 'active': true};
const type = {'id': 'type', 'name': 'Example', 'code': 'DT', 'active': false};
const source = {'id': 'source', 'name': 'Example', 'code': 'EX', 'type': 'unknown-type'};
Map<String, Object> nested(Object item) => {
  'data': [item], 'pagination': {'total': 1, 'page': 1, 'limit': 10},
};

void main() {
  late _Adapter adapter;
  late ApiClient client;
  late GuardedMasterDataRemote remote;
  late MasterScope scope;
  late bool current;
  String? token;
  setUp(() {
    adapter = _Adapter();
    client = ApiClient(config: ApiConfig(baseUrl: 'https://example.invalid/api/'),
      adapter: adapter);
    addTearDown(client.close);
    scope = MasterScope(origin: 'https://example.invalid', accountId: 'synthetic', scopeKey: 'site');
    current = true;
    token = 'synthetic-token';
    remote = GuardedMasterDataRemote(client: client, scope: scope,
      token: () => token, isScopeCurrent: () => current);
  });

  test('six routes preserve their distinct response shapes and query context', () async {
    final q = PageRequest(page: 1, limit: 10);
    adapter.body = nested(org);
    expect((await remote.organizations(q) as Ok<MasterPage<Organization>>).value.items.single.id, 'org');
    adapter.body = {'data': org};
    expect(await remote.organization('org'), isA<Ok<Organization>>());
    adapter.body = nested(model);
    expect(await remote.vehicleModels(q), isA<Ok<MasterPage<VehicleModel>>>());
    adapter.body = nested(type);
    expect(await remote.vehicleTypes(PageRequest(page: 1, limit: 10, active: false)),
      isA<Ok<MasterPage<VehicleType>>>());
    adapter.body = {'data': [source], 'total': 1};
    final result = await remote.dataSources(q) as Ok<MasterPage<DataSource>>;
    expect(result.value.metadataFromServer, isFalse);
    adapter.body = source;
    expect(await remote.dataSource('source'), isA<Ok<DataSource>>());
    expect(adapter.calls.map((c) => c.uri.path), [
      '/api/organizations', '/api/organizations/org', '/api/vehicle-models',
      '/api/vehicle-types', '/api/data-sources', '/api/data-sources/source',
    ]);
    for (final call in adapter.calls) {
      expect(call.method, 'GET');
      expect(call.headers['Authorization'], 'Bearer synthetic-token');
      expect(call.uri.queryParameters.containsKey('offset'), isFalse);
    }
    expect(adapter.calls[3].uri.queryParameters['active'], 'false');
    expect(adapter.calls[1].uri.hasQuery, isFalse);
  });

  test('scope origin mismatch fails before transport', () {
    expect(() => GuardedMasterDataRemote(client: client,
      scope: MasterScope(origin: 'https://other.invalid', accountId: 'a', scopeKey: 'site'),
      token: () => token, isScopeCurrent: () => true), throwsArgumentError);
    expect(adapter.calls, isEmpty);
  });

  test('missing token, unsafe identifier and unsupported query do not dispatch', () async {
    final q = PageRequest(page: 1, limit: 10);
    token = null;
    expect((await remote.organizations(q) as Err<MasterPage<Organization>>).failure,
      const AuthenticationFailure());
    token = 'bad\n';
    expect((await remote.organizations(q) as Err<MasterPage<Organization>>).failure,
      const SecurityFailure());
    token = 'synthetic-token';
    for (final id in ['../other', '%2e', 'a/b', 'a\n', '', '..']) {
      expect((await remote.organization(id) as Err<Organization>).failure,
        const InvalidOperationFailure());
    }
    final unsupported = await remote.dataSources(PageRequest(page: 1, limit: 10, active: true));
    expect((unsupported as Err<MasterPage<DataSource>>).failure, const InvalidOperationFailure());
    expect(adapter.calls, isEmpty);
  });

  test('revoked scope blocks request and discards late response', () async {
    current = false;
    expect((await remote.organization('org') as Err<Organization>).failure,
      const AuthorizationFailure());
    expect(adapter.calls, isEmpty);
    current = true;
    adapter.body = {'data': org};
    adapter.beforeReply = () => current = false;
    expect((await remote.organization('org') as Err<Organization>).failure,
      const AuthorizationFailure());
    expect(adapter.calls, hasLength(1));
  });

  test('scope revoked by credential supplier never reaches transport', () async {
    final revoking = GuardedMasterDataRemote(
      client: client, scope: scope,
      token: () {
        current = false;
        return 'synthetic-token';
      },
      isScopeCurrent: () => current,
    );
    final result = await revoking.organization('org');
    expect((result as Err<Organization>).failure, const AuthorizationFailure());
    expect(adapter.calls, isEmpty);
  });

  test('detail mismatch and malformed page metadata are typed failures', () async {
    adapter.body = {'data': org};
    expect((await remote.organization('other') as Err<Organization>).failure,
      const InvalidResponseFailure());
    adapter.body = {'data': [org], 'pagination': {'total': 0, 'page': 1, 'limit': 10}};
    final result = await remote.organizations(PageRequest(page: 1, limit: 10));
    expect((result as Err<MasterPage<Organization>>).failure, const ConflictFailure());
  });

  test('transport failures preserve HTTP mapping and never retry', () async {
    adapter.status = 503;
    adapter.body = {'message': 'synthetic-private'};
    expect((await remote.dataSource('source') as Err<DataSource>).failure, ServerFailure(503));
    adapter.status = 401;
    expect((await remote.dataSource('source') as Err<DataSource>).failure,
      const AuthenticationFailure());
    expect(adapter.calls, hasLength(2));
  });
}
