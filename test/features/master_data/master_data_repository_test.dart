import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/domain/usecase/usecase.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/master_data_remote.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/master_data_repository.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/master_data_usecases.dart';

Organization org(String id) => Organization(id: id, name: 'Example', code: id, active: true);
MasterPage<T> page<T extends MasterRecord>(PageRequest q, List<T> entries,
    int total, {int? limit}) => MasterPage(
  items: entries, total: total, page: q.page, limit: limit ?? q.limit,
  metadataFromServer: true,
);

final class _Remote implements ScopedMasterDataRemote {
  _Remote(this.scope);
  @override
  final MasterScope scope;
  final calls = <String>[];
  final limits = <int>[];
  Failure? sourceFailure;
  bool duplicates = false;
  Completer<Result<MasterPage<Organization>>>? gate;
  void Function()? afterModels;

  @override
  Future<Result<MasterPage<Organization>>> organizations(PageRequest q) async {
    calls.add('org');
    limits.add(q.limit);
    final pending = gate;
    if (pending != null) return pending.future;
    return Result.ok(page(q, [org(q.page == 1 || duplicates ? 'a' : 'b')], 2, limit: 1));
  }
  @override
  Future<Result<Organization>> organization(String id) async {
    calls.add('detail');
    return Result.ok(org(id));
  }
  @override
  Future<Result<MasterPage<VehicleModel>>> vehicleModels(PageRequest q) async {
    calls.add('models');
    afterModels?.call();
    return Result.ok(page<VehicleModel>(q, [], 0));
  }
  @override
  Future<Result<MasterPage<VehicleType>>> vehicleTypes(PageRequest q) async {
    calls.add('types');
    return Result.ok(page<VehicleType>(q, [], 0));
  }
  @override
  Future<Result<MasterPage<DataSource>>> dataSources(PageRequest q) async {
    calls.add('sources');
    final failure = sourceFailure;
    if (failure != null) return Result.error(failure);
    return Result.ok(page<DataSource>(q, [], 0));
  }
  @override
  Future<Result<DataSource>> dataSource(String id) async =>
      Result.ok(DataSource(id: id, name: 'Example', code: 'EX', type: 'example'));
}

void main() {
  late MasterScope scope;
  late _Remote remote;
  late ScopedMasterDataRepository repository;
  late bool current;
  setUp(() {
    scope = MasterScope(origin: 'https://example.invalid', accountId: 'a', scopeKey: 'site');
    remote = _Remote(scope);
    current = true;
    repository = ScopedMasterDataRepository(remote: remote, scope: scope,
      isScopeCurrent: () => current, clock: () => DateTime.utc(2026));
  });

  test('stage all four datasets with server effective limit and immutable result', () async {
    final result = await StageMasterSnapshot(repository)(const NoParams());
    final snapshot = (result as Ok<MasterSnapshot>).value;
    expect(snapshot.scope.matches(scope), isTrue);
    expect(snapshot.organizations.map((v) => v.id), ['a', 'b']);
    expect(remote.limits, [50, 1]);
    expect(remote.calls, ['org', 'org', 'models', 'types', 'sources']);
    expect(snapshot.downloadedAt, DateTime.utc(2026));
    expect(() => snapshot.organizations.clear(), throwsUnsupportedError);
  });

  test('final dataset failure returns no snapshot and retains typed failure', () async {
    remote.sourceFailure = RateLimitFailure(retryAfter: const Duration(seconds: 60));
    final result = await repository.stageSnapshot();
    expect((result as Err<MasterSnapshot>).failure, remote.sourceFailure);
    expect(remote.calls.last, 'sources');
    remote.sourceFailure = null;
    expect(await repository.stageSnapshot(), isA<Ok<MasterSnapshot>>());
  });

  test('duplicate page aborts before other datasets', () async {
    remote.duplicates = true;
    expect((await repository.stageSnapshot() as Err<MasterSnapshot>).failure,
      const ConflictFailure());
    expect(remote.calls, ['org', 'org']);
  });

  test('scope change aborts traversal and blocks later detail', () async {
    remote.afterModels = () => current = false;
    expect((await repository.stageSnapshot() as Err<MasterSnapshot>).failure,
      const AuthorizationFailure());
    expect(remote.calls, ['org', 'org', 'models']);
    expect((await GetOrganization(repository)('a') as Err<Organization>).failure,
      const AuthorizationFailure());
    expect(remote.calls.contains('detail'), isFalse);
  });

  test('mismatched account binding rejects stage before any read', () async {
    final other = ScopedMasterDataRepository(remote: remote,
      scope: MasterScope(origin: scope.origin, accountId: 'b', scopeKey: scope.scopeKey),
      isScopeCurrent: () => true, clock: DateTime.now);
    expect((await other.stageSnapshot() as Err<MasterSnapshot>).failure,
      const AuthorizationFailure());
    expect(remote.calls, isEmpty);
  });

  test('duplicate refresh rejected before a second traversal', () async {
    final gate = Completer<Result<MasterPage<Organization>>>();
    remote.gate = gate;
    final first = repository.stageSnapshot();
    try {
      expect((await repository.stageSnapshot() as Err<MasterSnapshot>).failure,
        const InvalidOperationFailure());
      expect(remote.calls, ['org']);
    } finally {
      gate.complete(const Result.error(NetworkFailure()));
      await first;
    }
    expect((await first as Err<MasterSnapshot>).failure, const NetworkFailure());
  });

  test('detail use cases preserve identity and never publish storage', () async {
    expect((await GetOrganization(repository)('a') as Ok<Organization>).value.id, 'a');
    expect((await GetDataSource(repository)('source') as Ok<DataSource>).value.id, 'source');
  });
}
