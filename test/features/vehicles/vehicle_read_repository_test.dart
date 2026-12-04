import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/network/api_client.dart';
import 'package:ottogo_fms_technician/core/network/api_config.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/domain/vehicle.dart';
import 'package:ottogo_fms_technician/domain/vehicle_download.dart';
import 'package:ottogo_fms_technician/features/vehicles/data/guarded_vehicle_remote.dart';
import 'package:ottogo_fms_technician/features/vehicles/domain/vehicle_read_repository.dart';

final class _Adapter implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  final replies = <Object>[];
  int status = 200;
  void Function()? beforeReply;
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream,
      Future<void>? cancelFuture) async {
    calls.add(options);
    beforeReply?.call();
    return ResponseBody.fromString(jsonEncode(replies.removeAt(0)), status,
      headers: {Headers.contentTypeHeader: ['application/json']});
  }
  @override
  void close({bool force = false}) {}
}

Map<String, Object> vehicle(String id, {String org = 'org'}) => {
  'id': id, 'organizationId': org, 'active': true,
  'plateNumber': 'B 1234 XYZ',
  'groups': [{'id': 'g', 'organizationId': org}],
};
Map<String, Object> page(int n, String id) => {
  'data': [vehicle(id)], 'pagination': {'total': 2, 'page': n, 'limit': 1},
};

void main() {
  late _Adapter adapter;
  late VehicleReadRepository repository;
  late bool current;
  setUp(() {
    adapter = _Adapter();
    current = true;
    final client = ApiClient(config: ApiConfig(baseUrl: 'https://example.invalid/api/'),
      adapter: adapter);
    addTearDown(client.close);
    final workspace = VehicleWorkspace(account: MasterScope(
      origin: client.origin, accountId: 'a', scopeKey: 'site'),
      organizationId: 'org', groupId: 'g');
    repository = VehicleReadRepository(
      remote: GuardedVehicleRemote(client: client, workspace: workspace,
        token: () => 'synthetic-token', isScopeCurrent: () => current),
      workspace: workspace, isScopeCurrent: () => current, clock: () => DateTime.utc(2026));
  });

  test('bounded vehicle staging uses scope filters and effective server limit', () async {
    adapter.replies.addAll([page(1, 'a'), page(2, 'b')]);
    final result = await repository.stage() as Ok<VehicleSnapshot>;
    expect(result.value.vehicles.map((v) => v.id), ['a', 'b']);
    expect(adapter.calls.map((v) => v.uri.queryParameters['limit']), ['20', '1']);
    for (final call in adapter.calls) {
      expect(call.uri.path, '/api/vehicles');
      expect(call.uri.queryParameters['organizationId'], 'org');
      expect(call.uri.queryParameters['groupId'], 'g');
      expect(call.uri.queryParameters.containsKey('offset'), isFalse);
      expect(call.headers['Authorization'], 'Bearer synthetic-token');
    }
  });

  test('duplicate record and foreign scope abort entire snapshot', () async {
    adapter.replies.addAll([page(1, 'a'), page(2, 'a')]);
    expect((await repository.stage() as Err<VehicleSnapshot>).failure, const ConflictFailure());
    adapter.replies.add({'data': [vehicle('x', org: 'other')],
      'pagination': {'total': 1, 'page': 1, 'limit': 20}});
    expect((await repository.stage() as Err<VehicleSnapshot>).failure, const AuthorizationFailure());
  });

  test('plate with spaces uses exact encoded route; unsafe inputs rejected', () async {
    adapter.replies.add(vehicle('a'));
    expect(await repository.byPlate('B 1234 XYZ'), isA<Ok<Vehicle>>());
    expect(adapter.calls.single.uri.toString(),
      'https://example.invalid/api/vehicles/by-plate/B%201234%20XYZ');
    for (final value in ['../a', 'B%20A', 'B/A', 'B\nA']) {
      expect((await repository.byPlate(value) as Err<Vehicle>).failure,
        const InvalidOperationFailure());
    }
    expect(adapter.calls, hasLength(1));
  });

  test('meter and logs require scoped detail before reading child resource', () async {
    adapter.replies.addAll([vehicle('a'), {'vehicleId': 'a', 'hourMeter': 12},
      vehicle('a'), {'data': [], 'total': 2}]);
    expect((await repository.meter('a') as Ok<VehicleMeter>).value.hourMeter, 12);
    expect((await repository.adjustmentLogs('a') as Ok<AdjustmentHistory>).value.isComplete, isFalse);
    expect(adapter.calls.map((v) => v.uri.path), [
      '/api/vehicles/a', '/api/vehicles/a/meter', '/api/vehicles/a',
      '/api/vehicles/a/adjustment-logs',
    ]);
  });

  test('foreign detail blocks meter request; wrong identity rejected', () async {
    adapter.replies.add(vehicle('a', org: 'other'));
    expect((await repository.meter('a') as Err<VehicleMeter>).failure, const AuthorizationFailure());
    adapter.replies.add(vehicle('b'));
    expect((await repository.detail('a') as Err<Vehicle>).failure, const InvalidResponseFailure());
    expect(adapter.calls, hasLength(2));
  });

  test('scope revocation discards late read and prevents further requests', () async {
    adapter.replies.add(vehicle('a'));
    adapter.beforeReply = () => current = false;
    expect((await repository.detail('a') as Err<Vehicle>).failure, const AuthorizationFailure());
    expect((await repository.meter('a') as Err<VehicleMeter>).failure, const AuthorizationFailure());
    expect(adapter.calls, hasLength(1));
  });

  test('exact HTTP failure survives without retry', () async {
    adapter.status = 503;
    adapter.replies.add({'message': 'synthetic'});
    expect((await repository.detail('a') as Err<Vehicle>).failure, ServerFailure(503));
    expect(adapter.calls, hasLength(1));
  });
}
