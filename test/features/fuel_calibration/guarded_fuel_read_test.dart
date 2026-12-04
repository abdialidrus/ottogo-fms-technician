import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/network/api_client.dart';
import 'package:ottogo_fms_technician/core/network/api_config.dart';
import 'package:ottogo_fms_technician/domain/fuel_calibration.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/domain/vehicle_download.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/data/guarded_fuel_read_remote.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_read_repository.dart';
import 'package:ottogo_fms_technician/features/vehicles/data/guarded_vehicle_remote.dart';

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

Map<String, Object> vehicle({String org = 'org'}) => {
  'id': 'v', 'organizationId': org, 'active': true,
  'groups': [{'id': 'g', 'organizationId': org}],
};
Map<String, Object> point({String parent = 'c', String id = 'p'}) => {
  'id': id, 'calibrationId': parent, 'mv': 1200, 'liters': 12.5,
  'active': true, 'createdAt': '2026-01-01T00:00:00Z',
};
Map<String, Object> master({String id = 'c', String org = 'org'}) => {
  'id': id, 'vehicleId': 'v', 'vehicle': vehicle(org: org),
  'tankCapacityL': 120.5, 'active': true,
  'createdAt': '2026-01-01T00:00:00Z', 'points': <Object>[],
};
const selection = FuelSelection(vehicleId: 'v', calibrationId: 'c');

void main() {
  late _Adapter adapter;
  late FuelReadRepository repository;
  late bool current;
  setUp(() {
    adapter = _Adapter();
    current = true;
    final client = ApiClient(config: ApiConfig(baseUrl: 'https://example.invalid/api/'),
      adapter: adapter);
    addTearDown(client.close);
    final workspace = VehicleWorkspace(account: MasterScope(origin: client.origin,
      accountId: 'a', scopeKey: 's'), organizationId: 'org', groupId: 'g');
    final remote = GuardedFuelReadRemote(client: client, workspace: workspace,
      vehicleRemote: GuardedVehicleRemote(client: client, workspace: workspace,
        token: () => 'synthetic-token', isScopeCurrent: () => current),
      token: () => 'synthetic-token', isScopeCurrent: () => current,
      clock: () => DateTime.utc(2026));
    repository = FuelReadRepository(remote: remote, workspace: workspace,
      isScopeCurrent: () => current);
  });

  test('list traverses effective limit with only documented query keys', () async {
    adapter.replies.addAll([
      vehicle(), {'data': [master()], 'pagination': {'total': 2, 'page': 1, 'limit': 1}},
      vehicle(), {'data': [master(id: 'd')], 'pagination': {'total': 2, 'page': 2, 'limit': 1}},
    ]);
    final result = (await ListFuelCalibrations(repository)('v') as Ok<List<FuelCalibration>>).value;
    expect(result.map((c) => c.id), ['c', 'd']);
    expect(adapter.calls[1].uri.queryParameters, {'vehicleId': 'v', 'page': '1', 'limit': '50'});
    expect(adapter.calls[3].uri.queryParameters, {'vehicleId': 'v', 'page': '2', 'limit': '1'});
  });

  test('snapshot reads scoped vehicle, master and dedicated points in order', () async {
    adapter.replies.addAll([vehicle(), {'data': master()}, {'data': [point()]}]);
    final result = (await GetFuelSnapshot(repository)(selection) as Ok<FuelCalibrationSnapshot>).value;
    expect(result.calibration.points, isEmpty);
    expect(result.points.single.id, 'p');
    expect(result.completenessVerified, isFalse);
    expect(adapter.calls.map((c) => c.uri.path), [
      '/api/vehicles/v', '/api/fuel-calibrations/c', '/api/fuel-calibrations/c/points',
    ]);
    for (final call in adapter.calls) {
      expect(call.method, 'GET');
      expect(call.headers['Authorization'], 'Bearer synthetic-token');
    }
  });

  test('foreign vehicle or foreign master blocks points request', () async {
    adapter.replies.add(vehicle(org: 'other'));
    expect((await repository.snapshot(selection) as Err<FuelCalibrationSnapshot>).failure,
      const AuthorizationFailure());
    adapter.replies.addAll([vehicle(), {'data': master(org: 'other')}]);
    expect((await repository.snapshot(selection) as Err<FuelCalibrationSnapshot>).failure,
      const AuthorizationFailure());
    expect(adapter.calls, hasLength(3));
  });

  test('wrong parent and duplicate point IDs do not produce snapshot', () async {
    for (final points in [[point(parent: 'other')], [point(), point()]]) {
      adapter.replies.addAll([vehicle(), {'data': master()}, {'data': points}]);
      expect((await repository.snapshot(selection) as Err<FuelCalibrationSnapshot>).failure,
        const InvalidResponseFailure());
    }
  });

  test('scope revocation between reads or during points discards result', () async {
    adapter.replies.addAll([vehicle(), {'data': master()}, {'data': [point()]}]);
    adapter.beforeReply = () { if (adapter.calls.length == 3) current = false; };
    expect((await repository.snapshot(selection) as Err<FuelCalibrationSnapshot>).failure,
      const AuthorizationFailure());
    expect(await repository.listForVehicle('v'), isA<Err<List<FuelCalibration>>>());
    expect(adapter.calls, hasLength(3));
  });

  test('unsafe calibration ID blocked before vehicle request; HTTP error preserved', () async {
    expect(await repository.snapshot(const FuelSelection(vehicleId: 'v', calibrationId: '../c')),
      isA<Err<FuelCalibrationSnapshot>>());
    expect(adapter.calls, isEmpty);
    adapter.replies.addAll([vehicle(), {'data': master()}, {'message': 'synthetic'}]);
    adapter.beforeReply = () { if (adapter.calls.length == 3) adapter.status = 503; };
    expect((await repository.snapshot(selection) as Err<FuelCalibrationSnapshot>).failure,
      ServerFailure(503));
    expect(adapter.calls, hasLength(3));
  });
}
