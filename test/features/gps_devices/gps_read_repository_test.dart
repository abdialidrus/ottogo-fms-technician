import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/network/api_client.dart';
import 'package:ottogo_fms_technician/core/network/api_config.dart';
import 'package:ottogo_fms_technician/domain/device_download.dart';
import 'package:ottogo_fms_technician/domain/gps_device.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/features/gps_devices/data/guarded_device_remote.dart';
import 'package:ottogo_fms_technician/features/gps_devices/domain/gps_read_repository.dart';

final class _Adapter implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  final replies = <Object>[];
  void Function()? beforeReply;
  int status = 200;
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

Map<String, Object> device(String id, {String org = 'org', bool active = true}) => {
  'id': id, 'active': true, 'externalId': 'GPS-$id', 'simNumber': '001234',
  'groups': [{'id': 'g', 'organizationId': org, 'active': active}],
};
Map<String, Object> page(List<Object> data) => {'data': data};

void main() {
  late _Adapter adapter;
  late GpsReadRepository repository;
  late bool current;
  setUp(() {
    adapter = _Adapter();
    current = true;
    final client = ApiClient(config: ApiConfig(baseUrl: 'https://example.invalid/api/'),
      adapter: adapter);
    addTearDown(client.close);
    final scope = DeviceScope(account: MasterScope(
      origin: client.origin, accountId: 'a', scopeKey: 'site'),
      organizationId: 'org', groupId: 'g');
    repository = GpsReadRepository(
      remote: GuardedDeviceRemote(client: client, scope: scope,
        token: () => 'synthetic-token', isScopeCurrent: () => current),
      scope: scope, isScopeCurrent: () => current, clock: () => DateTime.utc(2026));
  });

  test('short pages continue; empty page yields unverified scoped candidate', () async {
    adapter.replies.addAll([page([device('a')]), page([device('b')]), page([]),
      page([{'id': 'b', 'active': true}, {'id': 'foreign', 'active': true}])]);
    final value = (await repository.stage() as Ok<DeviceDownloadCandidate>).value;
    expect(value.devices.map((v) => v.id), ['a', 'b']);
    expect(value.unassigned.map((v) => v.id), ['b']);
    expect(value.completenessVerified, isFalse);
    expect(value.devices.first.simNumber, '001234');
    expect(adapter.calls.take(3).map((v) => v.uri.queryParameters['page']), ['1','2','3']);
    for (final call in adapter.calls.take(3)) {
      expect(call.uri.queryParameters['groupId'], 'g');
      expect(call.uri.queryParameters.containsKey('organizationId'), isFalse);
      expect(call.uri.queryParameters.containsKey('offset'), isFalse);
    }
    expect(adapter.calls.last.uri.path, '/api/devices/unassigned');
    expect(adapter.calls.last.uri.hasQuery, isFalse);
  });

  test('repeated IDs abort candidate before unassigned request', () async {
    adapter.replies.addAll([page([device('a')]), page([device('a')])]);
    expect((await repository.stage() as Err<DeviceDownloadCandidate>).failure, const ConflictFailure());
    expect(adapter.calls, hasLength(2));
  });

  test('foreign or inactive group cannot enter inventory', () async {
    adapter.replies.add(page([device('a', org: 'other')]));
    expect((await repository.stage() as Err<DeviceDownloadCandidate>).failure, const AuthorizationFailure());
    adapter.replies.add(device('a', active: false));
    expect((await repository.detail('a') as Err<GpsDevice>).failure, const AuthorizationFailure());
  });

  test('detail preserves external ID and rejects reserved route and mismatch', () async {
    adapter.replies.add(device('a'));
    expect((await repository.detail('a') as Ok<GpsDevice>).value.externalId, 'GPS-a');
    for (final id in ['unassigned','UNASSIGNED','../a','a%2Fb']) {
      expect((await repository.detail(id) as Err<GpsDevice>).failure, const InvalidOperationFailure());
    }
    adapter.replies.add(device('b'));
    expect((await repository.detail('a') as Err<GpsDevice>).failure, const InvalidResponseFailure());
    expect(adapter.calls, hasLength(2));
  });

  test('revocation stops download before later page', () async {
    adapter.replies.add(page([device('a')]));
    adapter.beforeReply = () => current = false;
    expect((await repository.stage() as Err<DeviceDownloadCandidate>).failure, const AuthorizationFailure());
    expect(adapter.calls, hasLength(1));
  });

  test('failed unassigned read yields no candidate and no retry', () async {
    adapter.replies.addAll([page([]), {'message': 'synthetic'}]);
    var count = 0;
    adapter.beforeReply = () { if (++count == 2) adapter.status = 503; };
    expect((await repository.stage() as Err<DeviceDownloadCandidate>).failure, ServerFailure(503));
    expect(adapter.calls, hasLength(2));
  });
}
