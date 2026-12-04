import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/network/api_client.dart';
import 'package:ottogo_fms_technician/core/network/api_config.dart';
import 'package:ottogo_fms_technician/domain/device_assignment.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/domain/vehicle_download.dart';
import 'package:ottogo_fms_technician/features/device_assignment/data/guarded_assignment_history_remote.dart';
import 'package:ottogo_fms_technician/features/device_assignment/domain/assignment_history_repository.dart';
import 'package:ottogo_fms_technician/features/vehicles/data/guarded_vehicle_remote.dart';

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
Map<String, Object> vehicle({String org = 'org'}) => {
  'id': 'encoded-v', 'organizationId': org, 'active': true,
  'groups': [{'id': 'g', 'organizationId': org}],
};
Map<String, Object?> row({int org = 20, int vehicleId = 10}) => {
  'ID': 1, 'VehicleID': vehicleId, 'DeviceID': 30, 'OrganizationID': org,
  'Active': true, 'DeviceActive': false,
  'AssignedAt': '2026-01-01T07:00:00+07:00', 'UnassignedAt': null,
};

void main() {
  late _Adapter adapter;
  late AssignmentHistoryRepository repository;
  late HistoryIdentity identity;
  late bool current;
  late bool trusted;
  setUp(() {
    adapter = _Adapter();
    current = true;
    trusted = true;
    final client = ApiClient(config: ApiConfig(baseUrl: 'https://example.invalid/api/'),
      adapter: adapter);
    addTearDown(client.close);
    final scope = VehicleWorkspace(account: MasterScope(origin: client.origin,
      accountId: 'a', scopeKey: 's'), organizationId: 'org', groupId: 'g');
    identity = HistoryIdentity(workspace: scope, encodedVehicleId: 'encoded-v',
      numericVehicleId: 10, numericOrganizationId: 20);
    final remote = GuardedAssignmentHistoryRemote(client: client, workspace: scope,
      vehicleRemote: GuardedVehicleRemote(client: client, workspace: scope,
        token: () => 'synthetic-token', isScopeCurrent: () => current),
      token: () => 'synthetic-token', isScopeCurrent: () => current,
      isTrustedMapping: (_) => trusted, clock: () => DateTime.utc(2026));
    repository = AssignmentHistoryRepository(remote: remote, workspace: scope,
      isScopeCurrent: () => current);
  });

  test('trusted mapping and scoped vehicle precede exact history GET', () async {
    adapter.replies.addAll([vehicle(), {'data': [row()]}]);
    final result = (await GetAssignmentHistory(repository)(identity)
      as Ok<DeviceAssignmentHistory>).value;
    expect(result.records.single.vehicleId, 10);
    expect(result.records.single.assignedAt, DateTime.utc(2026, 1, 1));
    expect(result.completenessVerified, isFalse);
    expect(adapter.calls.map((c) => c.uri.path),
      ['/api/vehicles/encoded-v', '/api/vehicles/encoded-v/device-history']);
    for (final call in adapter.calls) {
      expect(call.method, 'GET');
      expect(call.uri.hasQuery, isFalse);
      expect(call.headers['Authorization'], 'Bearer synthetic-token');
    }
  });

  test('untrusted mapping fails before even vehicle read', () async {
    trusted = false;
    expect((await repository.history(identity) as Err<DeviceAssignmentHistory>).failure,
      const InvalidOperationFailure());
    expect(adapter.calls, isEmpty);
  });

  test('foreign vehicle and numeric row mismatch rejected', () async {
    adapter.replies.add(vehicle(org: 'other'));
    expect((await repository.history(identity) as Err<DeviceAssignmentHistory>).failure,
      const AuthorizationFailure());
    expect(adapter.calls, hasLength(1));
    adapter.replies.addAll([vehicle(), {'data': [row(org: 21)]}]);
    expect((await repository.history(identity) as Err<DeviceAssignmentHistory>).failure,
      const AuthorizationFailure());
  });

  test('mapping loss between detail and history prevents second request', () async {
    adapter.replies.add(vehicle());
    adapter.beforeReply = () => trusted = false;
    expect((await repository.history(identity) as Err<DeviceAssignmentHistory>).failure,
      const InvalidOperationFailure());
    expect(adapter.calls, hasLength(1));
  });

  test('revocation discards late history result', () async {
    adapter.replies.addAll([vehicle(), {'data': [row()]}]);
    adapter.beforeReply = () { if (adapter.calls.length == 2) current = false; };
    expect((await repository.history(identity) as Err<DeviceAssignmentHistory>).failure,
      const AuthorizationFailure());
    expect(adapter.calls, hasLength(2));
  });

  test('empty history is not completeness proof; HTTP failure preserved', () async {
    adapter.replies.addAll([vehicle(), {'data': []}]);
    final result = (await repository.history(identity) as Ok<DeviceAssignmentHistory>).value;
    expect(result.records, isEmpty);
    expect(result.completenessVerified, isFalse);
    adapter.replies.addAll([vehicle(), {'message': 'synthetic'}]);
    adapter.beforeReply = () { if (adapter.calls.length == 4) adapter.status = 503; };
    expect((await repository.history(identity) as Err<DeviceAssignmentHistory>).failure,
      ServerFailure(503));
    expect(adapter.calls, hasLength(4));
  });
}
