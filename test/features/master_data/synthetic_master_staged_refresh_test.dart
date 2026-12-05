import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_models.dart';
import 'package:ottogo_fms_technician/core/storage/domain/workspace_admission.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/master_bundle.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/master_bundle_rows.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/synthetic_master_staged_refresh.dart';

MasterBundleIdentity identity({
  String account = 'synthetic-master-a',
  String store = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  String group = 'group-a',
  String epoch = 'epoch-a',
  String generation = 'g1',
}) {
  final owner = AccountStoreIdentity(
    environment: StorageEnvironment.development,
    apiBase: Uri.parse('https://master-fixture.example.invalid/api/'),
    accountId: account,
  );
  return MasterBundleIdentity(
    partition: MasterBundlePartition(
      binding: AccountStoreBinding(owner: owner, storeId: StoreId(store)),
      workspace: WorkspaceIdentity(
        owner: owner, organizationId: 'org-a', groupId: group, epoch: epoch,
      ),
    ), generationId: generation,
  );
}

MasterOrganizationRow org(String id, {String label = 'Fixture'}) =>
    MasterOrganizationRow(id: id, name: label, code: label, active: false);

MasterPageEvidence evidenceFor(MasterDatasetKind kind) =>
    kind == MasterDatasetKind.dataSources
        ? MasterPageEvidence.rootTotalRequestContext
        : MasterPageEvidence.nestedServer;

Result<SyntheticMasterPage> page(
  SyntheticMasterPageRequest request, {
  int total = 0,
  int? limit,
  int? number,
  MasterPageEvidence? evidence,
  List<MasterBundleRow> rows = const [],
}) => Result.ok(SyntheticMasterPage(
  request: request, evidence: evidence ?? evidenceFor(request.kind),
  page: number ?? request.page, limit: limit ?? request.limit, total: total,
  rows: rows,
));

typedef _Fetch = FutureOr<Result<SyntheticMasterPage>> Function(
  SyntheticMasterPageRequest request, MasterRefreshCancellation signal,
);

final class _Source implements SyntheticMasterPageSource {
  final requests = <SyntheticMasterPageRequest>[];
  final signals = <MasterRefreshCancellation>[];
  _Fetch? onFetch;

  @override
  Future<Result<SyntheticMasterPage>> fetch(
    SyntheticMasterPageRequest request, MasterRefreshCancellation cancellation,
  ) async {
    requests.add(request);
    signals.add(cancellation);
    return onFetch == null ? page(request) : await onFetch!(request, cancellation);
  }
}

final class _Fixture {
  _Fixture() {
    ticket = admission.activate(id.partition.workspace);
    refresh = SyntheticMasterStagedRefresh(
      partition: id.partition, admission: admission, ticket: ticket,
      source: source, clock: () => clock?.call() ??
          anchor.add(Duration(microseconds: ticks++)),
    );
  }

  final id = identity();
  final admission = WorkspaceAdmission();
  final source = _Source();
  final anchor = DateTime.utc(2026, 1, 1);
  late final WorkspaceTicket ticket;
  late final SyntheticMasterStagedRefresh refresh;
  DateTime Function()? clock;
  int ticks = 0;

  Future<Result<MasterBundle>> stage() => refresh.stage(id);
}

void main() {
  test('four sequential datasets retain exact observed empty manifests', () async {
    final f = _Fixture();
    final result = await f.stage();
    final bundle = (result as Ok<MasterBundle>).value;
    expect(bundle.identity, f.id);
    expect(f.source.requests.map((r) => r.kind), MasterDatasetKind.values);
    expect(f.source.requests.map((r) => r.limit), [50, 50, 50, 10]);
    expect(bundle.datasets.values.every((d) =>
        d.rows.isEmpty && d.manifest.pageCount == 1 &&
        d.manifest.coverage == MasterCoverage.completeObserved), isTrue);
    expect(bundle.observedFrom, f.anchor);
    expect(bundle.observedThrough, f.anchor.add(const Duration(microseconds: 7)));
    expect(bundle.datasets[MasterDatasetKind.dataSources]!.manifest.evidence,
        MasterPageEvidence.rootTotalRequestContext);
  });

  test('nested clamp drives exact next page and independent manifest', () async {
    final f = _Fixture();
    f.source.onFetch = (r, _) {
      if (r.kind != MasterDatasetKind.organizations) return page(r);
      return page(r, total: 3, limit: 2,
          rows: r.page == 1 ? [org('a'), org('b')] : [org('c')]);
    };
    final bundle = (await f.stage() as Ok<MasterBundle>).value;
    final orgs = bundle.datasets[MasterDatasetKind.organizations]!;
    expect(orgs.rows.map((r) => r.id), ['a', 'b', 'c']);
    expect(orgs.manifest.requestedPageSize, 50);
    expect(orgs.manifest.effectivePageSize, 2);
    expect(orgs.manifest.pageCount, 2);
    expect(f.source.requests.map((r) => r.limit), [50, 2, 50, 50, 10]);
    expect(f.source.requests.map((r) => r.page), [1, 2, 1, 1, 1]);
    expect(() => orgs.rows.clear(), throwsUnsupportedError);
  });

  test('root total traversal retains requested limit and exact final page', () async {
    final f = _Fixture();
    f.source.onFetch = (r, _) {
      if (r.kind != MasterDatasetKind.dataSources) return page(r);
      return page(r, total: 11, rows: List.generate(r.page == 1 ? 10 : 1,
          (i) => MasterDataSourceRow(id: 's-${r.page}-$i',
            name: 'Fixture', code: 'S', type: 'fixture')));
    };
    final bundle = (await f.stage() as Ok<MasterBundle>).value;
    final sources = bundle.datasets[MasterDatasetKind.dataSources]!;
    expect(sources.rows.length, 11);
    expect(sources.manifest.pageCount, 2);
    expect(f.source.requests.where((r) => r.kind == MasterDatasetKind.dataSources)
        .map((r) => r.limit), [10, 10]);
  });

  test('different account store workspace or stale ticket denies before fetch', () async {
    final f = _Fixture();
    for (final other in [
      identity(account: 'synthetic-master-b'), identity(store: 'b' * 32),
      identity(group: 'group-b'), identity(epoch: 'epoch-b'),
    ]) {
      expect((await f.refresh.stage(other) as Err<MasterBundle>).failure,
          const AuthorizationFailure());
    }
    f.admission.activate(f.id.partition.workspace);
    expect((await f.stage() as Err<MasterBundle>).failure, const AuthorizationFailure());
    expect(f.source.requests, isEmpty);
  });

  test('metadata mismatch page number and upward effective limit fail before next request', () async {
    for (final fetch in <_Fetch>[
      (r, _) => page(r, evidence: MasterPageEvidence.rootTotalRequestContext),
      (r, _) => page(r, number: 2),
      (r, _) => page(r, limit: 51),
      (r, _) => page(r, limit: 0),
      (r, _) => page(r, total: -1),
    ]) {
      final f = _Fixture();
      f.source.onFetch = fetch;
      expect((await f.stage() as Err<MasterBundle>).failure, const InvalidResponseFailure());
      expect(f.source.requests, hasLength(1));
    }
  });

  test('root limit and evidence cannot be inferred from nested metadata', () async {
    for (final fetch in <_Fetch>[
      (r, _) => page(r, limit: 5),
      (r, _) => page(r, evidence: MasterPageEvidence.nestedServer),
    ]) {
      final f = _Fixture();
      f.source.onFetch = (r, signal) => r.kind == MasterDatasetKind.dataSources
          ? fetch(r, signal) : page(r);
      expect((await f.stage() as Err<MasterBundle>).failure, const InvalidResponseFailure());
      expect(f.source.requests, hasLength(4));
    }
  });

  test('impossible total is rejected on first page for nested and root', () async {
    for (final total in [10001, 201]) {
      final f = _Fixture();
      f.source.onFetch = (r, _) => page(r, total: total,
          limit: total == 201 ? 1 : 50);
      expect((await f.stage() as Err<MasterBundle>).failure, const InvalidOperationFailure());
      expect(f.source.requests, hasLength(1));
    }
    final f = _Fixture();
    f.source.onFetch = (r, _) => page(r,
        total: r.kind == MasterDatasetKind.dataSources ? 2001 : 0);
    expect((await f.stage() as Err<MasterBundle>).failure, const InvalidOperationFailure());
    expect(f.source.requests, hasLength(4));
  });

  test('changing total or subsequent effective limit aborts traversal', () async {
    for (final changeTotal in [true, false]) {
      final f = _Fixture();
      f.source.onFetch = (r, _) => r.page == 1
          ? page(r, total: 3, limit: 2, rows: [org('a'), org('b')])
          : page(r, total: changeTotal ? 4 : 3,
              limit: changeTotal ? 2 : 1, rows: [org('c')]);
      expect((await f.stage() as Err<MasterBundle>).failure, const ConflictFailure());
      expect(f.source.requests, hasLength(2));
    }
  });

  test('duplicate IDs short page and nonempty zero total are rejected', () async {
    for (final fetch in <_Fetch>[
      (r, _) => page(r, total: 2, limit: 1, rows: [org('a')]),
      (r, _) => page(r, total: 3, limit: 2, rows: [org('a')]),
      (r, _) => page(r, total: 0, rows: [org('a')]),
    ]) {
      final f = _Fixture();
      f.source.onFetch = fetch;
      expect((await f.stage() as Err<MasterBundle>).failure, const ConflictFailure());
      expect(f.source.requests.every((r) => r.kind == MasterDatasetKind.organizations), isTrue);
    }
  });

  test('wrong row kind and over-request page copy fail closed', () async {
    final f = _Fixture();
    f.source.onFetch = (r, _) => page(r, total: 1, rows: [
      MasterDataSourceRow(id: 'source', name: 'Fixture', code: 'S', type: 'fixture'),
    ]);
    expect((await f.stage() as Err<MasterBundle>).failure, const InvalidResponseFailure());
    f.source.onFetch = (r, _) => page(r, total: 51,
        rows: List.generate(51, (i) => org('org-$i')));
    expect((await f.stage() as Err<MasterBundle>).failure, const InvalidResponseFailure());
  });

  test('response echo from another request is rejected even with same page number', () async {
    final f = _Fixture();
    final first = await f.stage();
    expect(first, isA<Ok<MasterBundle>>());
    final old = f.source.requests.first;
    f.source.onFetch = (_, __) => page(old);
    expect((await f.stage() as Err<MasterBundle>).failure, const InvalidResponseFailure());
    expect(f.source.requests, hasLength(5));
  });

  test('final dataset failure returns no partial bundle and no automatic retry', () async {
    final f = _Fixture();
    final failure = RateLimitFailure(retryAfter: const Duration(seconds: 60));
    f.source.onFetch = (r, _) => r.kind == MasterDatasetKind.dataSources
        ? Result.error(failure) : page(r);
    expect((await f.stage() as Err<MasterBundle>).failure, failure);
    expect(f.source.requests, hasLength(4));
    f.source.onFetch = null;
    expect(await f.stage(), isA<Ok<MasterBundle>>());
  });

  test('concurrent stage denied until pending operation settles', () async {
    final f = _Fixture();
    final gate = Completer<Result<SyntheticMasterPage>>();
    f.source.onFetch = (_, __) => gate.future;
    final pending = f.stage();
    expect((await f.stage() as Err<MasterBundle>).failure, const InvalidOperationFailure());
    expect(f.source.requests, hasLength(1));
    gate.complete(const Result.error(NetworkFailure()));
    expect((await pending as Err<MasterBundle>).failure, const NetworkFailure());
  });

  test('explicit revoke signals pending callback and suppresses late success', () async {
    final f = _Fixture();
    final gate = Completer<Result<SyntheticMasterPage>>();
    f.source.onFetch = (_, __) => gate.future;
    final pending = f.stage();
    final request = f.source.requests.single;
    final signal = f.source.signals.single;
    f.refresh.revoke();
    expect(signal.isCancelled, isTrue);
    await signal.whenCancelled;
    expect((await f.stage() as Err<MasterBundle>).failure, const AuthorizationFailure());
    gate.complete(page(request));
    expect((await pending as Err<MasterBundle>).failure, const CancelledFailure());
    expect(f.source.requests, hasLength(1));
  });

  test('workspace reentry invalidates late response even when identity is equal', () async {
    final f = _Fixture();
    final gate = Completer<Result<SyntheticMasterPage>>();
    f.source.onFetch = (_, __) => gate.future;
    final pending = f.stage();
    f.admission.activate(f.id.partition.workspace);
    gate.complete(page(f.source.requests.single));
    expect((await pending as Err<MasterBundle>).failure, const CancelledFailure());
    expect(f.source.signals.single.isCancelled, isTrue);
    expect(f.source.requests, hasLength(1));
  });

  test('clock rollback and local time fail closed', () async {
    final local = _Fixture();
    local.clock = () => local.anchor.toLocal();
    expect((await local.stage() as Err<MasterBundle>).failure, const SecurityFailure());
    expect(local.source.requests, isEmpty);
    final rollback = _Fixture();
    var calls = 0;
    rollback.clock = () => rollback.anchor.subtract(Duration(seconds: calls++));
    expect((await rollback.stage() as Err<MasterBundle>).failure, const SecurityFailure());
    expect(rollback.source.requests, hasLength(1));
  });

  test('reentrant clock revocation cannot invoke source callback', () async {
    final f = _Fixture();
    f.clock = () {
      f.refresh.revoke();
      return f.anchor;
    };
    expect((await f.stage() as Err<MasterBundle>).failure, const CancelledFailure());
    expect(f.source.requests, isEmpty);
  });

  test('aggregate byte limit aborts accumulation before later datasets', () async {
    final f = _Fixture();
    final label = 'x' * 1024;
    f.source.onFetch = (r, _) {
      final rows = List<MasterBundleRow>.generate(50, (i) {
        final id = 'row-${r.page}-$i';
        return r.kind == MasterDatasetKind.organizations
            ? org(id, label: label)
            : MasterVehicleModelRow(
                id: id, brand: label, model: label, active: true,
              );
      });
      return page(r, total: 2500, rows: rows);
    };
    expect((await f.stage() as Err<MasterBundle>).failure, const InvalidOperationFailure());
    expect(f.source.requests.where((r) => r.kind == MasterDatasetKind.organizations),
        hasLength(50));
    expect(f.source.requests.where((r) => r.kind == MasterDatasetKind.vehicleModels).length,
        lessThan(50));
    expect(f.source.requests.any((r) => r.kind == MasterDatasetKind.vehicleTypes), isFalse);
  });

  test('unexpected current adapter programming error remains observable and releases busy guard', () async {
    final f = _Fixture();
    f.source.onFetch = (_, __) => throw StateError('fixture bug');
    await expectLater(f.stage(), throwsStateError);
    f.source.onFetch = null;
    expect(await f.stage(), isA<Ok<MasterBundle>>());
  });
}
