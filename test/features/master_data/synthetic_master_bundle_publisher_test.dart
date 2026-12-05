import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_models.dart';
import 'package:ottogo_fms_technician/core/storage/domain/workspace_admission.dart';
import 'package:ottogo_fms_technician/features/master_data/data/master_bundle_database.dart';
import 'package:ottogo_fms_technician/features/master_data/data/synthetic_master_bundle_publisher.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/master_bundle.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/master_bundle_ports.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/master_bundle_rows.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/synthetic_master_staged_refresh.dart';

MasterBundlePartition partition({
  String org = 'org-a', String group = 'group-a', String epoch = 'epoch-a',
  AccountStoreBinding? binding,
}) {
  final selected = binding ?? MasterBundleDatabase.fixtureBinding;
  return MasterBundlePartition(
    binding: selected,
    workspace: WorkspaceIdentity(
      owner: selected.owner, organizationId: org, groupId: group, epoch: epoch,
    ),
  );
}

MasterBundleIdentity generation(MasterBundlePartition scope, String id) =>
    MasterBundleIdentity(partition: scope, generationId: id);

final anchor = DateTime.utc(2026, 1, 1, 0, 0, 0, 0, 123);

MasterBundleRow row(MasterDatasetKind kind) => switch (kind) {
  MasterDatasetKind.organizations => MasterOrganizationRow(
    id: 'org', name: 'Fixture', code: 'O', active: false,
  ),
  MasterDatasetKind.vehicleModels => MasterVehicleModelRow(
    id: 'model', brand: 'Fixture', model: 'M', active: true,
    tankCapacityL: -1.25, defaultLowPercent: null, defaultReserveL: 0,
    createdAt: anchor,
  ),
  MasterDatasetKind.vehicleTypes => MasterVehicleTypeRow(
    id: 'type', code: 'T', name: 'Fixture', active: false, marker: '',
  ),
  MasterDatasetKind.dataSources => MasterDataSourceRow(
    id: 'source', name: 'Fixture', code: 'S', type: 'fixture-other',
  ),
};

Result<SyntheticMasterPage> page(SyntheticMasterPageRequest request, {bool empty = false}) =>
    Result.ok(SyntheticMasterPage(
      request: request,
      evidence: request.kind == MasterDatasetKind.dataSources
          ? MasterPageEvidence.rootTotalRequestContext
          : MasterPageEvidence.nestedServer,
      page: request.page, limit: request.limit, total: empty ? 0 : 1,
      rows: empty ? [] : [row(request.kind)],
    ));

final class _Source implements SyntheticMasterPageSource {
  final requests = <SyntheticMasterPageRequest>[];
  final signals = <MasterRefreshCancellation>[];
  FutureOr<Result<SyntheticMasterPage>> Function(SyntheticMasterPageRequest)? onFetch;
  bool empty = false;

  @override
  Future<Result<SyntheticMasterPage>> fetch(
    SyntheticMasterPageRequest request, MasterRefreshCancellation cancellation,
  ) async {
    requests.add(request);
    signals.add(cancellation);
    return onFetch == null ? page(request, empty: empty) : await onFetch!(request);
  }
}

final class _Fixture {
  _Fixture({
    Future<void> Function()? beforePointer,
    Future<void> Function()? afterCommit,
    Future<void> Function()? beforeReadReturn,
    Duration? maximumAge = const Duration(minutes: 5),
  }) : publisher = SyntheticMasterBundlePublisher(
    beforePointerForTest: beforePointer, afterCommitForTest: afterCommit,
    beforeReadReturnForTest: beforeReadReturn, fixtureMaximumAge: maximumAge,
  ) {
    ticket = publisher.activate(scope)!;
    addTearDown(publisher.drainAndClose);
  }

  final SyntheticMasterBundlePublisher publisher;
  final scope = partition();
  final source = _Source();
  late WorkspaceTicket ticket;

  Future<MasterBundlePublicationOutcome> publish(String next, {String? previous}) async {
    final result = await publisher.refreshAndPublish(
      ticket, generation(scope, next),
      expectedPrevious: previous == null ? null : generation(scope, previous),
      source: source, clock: () => anchor,
    );
    return (result as Ok<MasterBundlePublicationOutcome>).value;
  }

  Future<MasterPublicationAudit> audit() => publisher.auditForTest(scope);
  Future<Result<MasterCacheReceipt?>> read() => publisher.readActive(ticket, scope);
  Future<MasterCacheReceipt> receipt() async => (await read() as Ok<MasterCacheReceipt?>).value!;
}

void main() {
  test('four manifests and all typed payloads published as one generation', () async {
    final f = _Fixture();
    expect(await f.publish('g1'), MasterBundlePublicationOutcome.committedCurrent);
    final audit = await f.audit();
    expect(audit.activeGeneration, 'g1');
    expect(audit.generationCount, 1);
    expect(audit.manifestCount, 4);
    expect(audit.recordCounts.values, everyElement(1));
    expect(f.source.requests.map((r) => r.kind), MasterDatasetKind.values);
  });

  test('empty complete bundle is committed with four manifests and no rows', () async {
    final f = _Fixture();
    f.source.empty = true;
    expect(await f.publish('g1'), MasterBundlePublicationOutcome.committedCurrent);
    final audit = await f.audit();
    expect(audit.activeGeneration, 'g1');
    expect(audit.manifestCount, 4);
    expect(audit.recordCounts.values, everyElement(0));
  });

  test('CAS success retains old generation and exact payload counts', () async {
    final f = _Fixture();
    expect(await f.publish('g1'), MasterBundlePublicationOutcome.committedCurrent);
    expect(await f.publish('g2', previous: 'g1'), MasterBundlePublicationOutcome.committedCurrent);
    final audit = await f.audit();
    expect(audit.activeGeneration, 'g2');
    expect(audit.generationCount, 2);
    expect(audit.manifestCount, 8);
    expect(audit.recordCounts.values, everyElement(2));
  });

  test('stale or absent expected pointer does not write and does not latch review', () async {
    final f = _Fixture();
    await f.publish('g1');
    expect(await f.publish('g2'), MasterBundlePublicationOutcome.previousMismatch);
    expect(await f.publish('g2', previous: 'other'), MasterBundlePublicationOutcome.previousMismatch);
    expect(f.publisher.reviewRequired, isFalse);
    final audit = await f.audit();
    expect(audit.activeGeneration, 'g1');
    expect(audit.generationCount, 1);
    expect(audit.manifestCount, 4);
  });

  test('existing generation ID cannot be reused even if no longer active', () async {
    final f = _Fixture();
    await f.publish('g1');
    await f.publish('g2', previous: 'g1');
    expect(await f.publish('g2', previous: 'g2'), MasterBundlePublicationOutcome.previousMismatch);
    expect(await f.publish('g1', previous: 'g2'), MasterBundlePublicationOutcome.previousMismatch);
    expect((await f.audit()).activeGeneration, 'g2');
    expect((await f.audit()).generationCount, 2);
  });

  test('foreign binding, scope, previous identity and stale tickets denied', () async {
    final f = _Fixture();
    final otherBinding = AccountStoreBinding(
      owner: f.scope.binding.owner, storeId: StoreId('b' * 32),
    );
    expect(f.publisher.activate(partition(binding: otherBinding)), isNull);
    final foreign = partition(group: 'group-b');
    final otherEpoch = partition(epoch: 'epoch-b');
    for (final id in [generation(foreign, 'g1'), generation(otherEpoch, 'g1')]) {
      final result = await f.publisher.refreshAndPublish(
        f.ticket, id, expectedPrevious: null, source: f.source, clock: () => anchor,
      );
      expect((result as Ok<MasterBundlePublicationOutcome>).value,
          MasterBundlePublicationOutcome.denied);
    }
    final previous = await f.publisher.refreshAndPublish(
      f.ticket, generation(f.scope, 'g1'), expectedPrevious: generation(foreign, 'g0'),
      source: f.source, clock: () => anchor,
    );
    expect((previous as Ok<MasterBundlePublicationOutcome>).value,
        MasterBundlePublicationOutcome.denied);
    f.publisher.activate(f.scope);
    expect(await f.publish('g1'), MasterBundlePublicationOutcome.denied);
    expect(f.source.requests, isEmpty);
  });

  test('different epochs have independent active pointers', () async {
    final f = _Fixture();
    await f.publish('g1');
    final other = partition(epoch: 'epoch-b');
    final ticket = f.publisher.activate(other)!;
    final result = await f.publisher.refreshAndPublish(
      ticket, generation(other, 'g1'), expectedPrevious: null,
      source: f.source, clock: () => anchor,
    );
    expect((result as Ok<MasterBundlePublicationOutcome>).value,
        MasterBundlePublicationOutcome.committedCurrent);
    expect((await f.audit()).activeGeneration, 'g1');
    expect((await f.publisher.auditForTest(other)).generationCount, 1);
    expect(await f.publish('g2', previous: 'g1'), MasterBundlePublicationOutcome.denied);
  });

  test('final dataset failure preserves prior pointer and propagates failure', () async {
    final f = _Fixture();
    await f.publish('g1');
    f.source.onFetch = (request) => request.kind == MasterDatasetKind.dataSources
        ? const Result.error(NetworkFailure()) : page(request);
    final result = await f.publisher.refreshAndPublish(
      f.ticket, generation(f.scope, 'g2'), expectedPrevious: generation(f.scope, 'g1'),
      source: f.source, clock: () => anchor,
    );
    expect((result as Err<MasterBundlePublicationOutcome>).failure, const NetworkFailure());
    expect((await f.audit()).generationCount, 1);
    expect((await f.audit()).activeGeneration, 'g1');
    expect(f.publisher.reviewRequired, isFalse);
  });

  test('one owner rejects concurrent refresh and activation while staging', () async {
    final f = _Fixture();
    final gate = Completer<Result<SyntheticMasterPage>>();
    f.source.onFetch = (_) => gate.future;
    final pending = f.publish('g1');
    expect(await f.publish('g2'), MasterBundlePublicationOutcome.busy);
    expect(f.publisher.activate(f.scope), isNull);
    await expectLater(f.audit(), throwsStateError);
    f.publisher.revoke();
    expect(f.source.signals.single.isCancelled, isTrue);
    gate.complete(page(f.source.requests.single));
    expect(await pending, MasterBundlePublicationOutcome.denied);
    expect((await f.audit()).generationCount, 0);
    expect(f.publisher.reviewRequired, isFalse);
  });

  test('prepointer fault preserves old generation and latches review', () async {
    var fail = false;
    final f = _Fixture(beforePointer: () async {
      if (fail) throw StateError('fabricated prepointer failure');
    });
    await f.publish('g1');
    fail = true;
    expect(await f.publish('g2', previous: 'g1'), MasterBundlePublicationOutcome.requiresReview);
    final audit = await f.audit();
    expect(audit.activeGeneration, 'g1');
    expect(audit.generationCount, 1);
    expect(audit.manifestCount, 4);
    expect(audit.recordCounts.values, everyElement(1));
    expect(f.publisher.reviewRequired, isTrue);
    expect(f.publisher.activate(f.scope), isNull);
    expect(await f.publish('g3', previous: 'g1'), MasterBundlePublicationOutcome.denied);
  });

  test('revocation before pointer prevents publication and requires review', () async {
    final reached = Completer<void>();
    final release = Completer<void>();
    final f = _Fixture(beforePointer: () async {
      reached.complete();
      await release.future;
    });
    final pending = f.publish('g1');
    await reached.future;
    f.publisher.revoke();
    expect(f.publisher.activate(f.scope), isNull);
    release.complete();
    expect(await pending, MasterBundlePublicationOutcome.requiresReview);
    final audit = await f.audit();
    expect(audit.activeGeneration, isNull);
    expect(audit.generationCount, 0);
    expect(audit.manifestCount, 0);
    expect(audit.recordCounts.values, everyElement(0));
  });

  test('revocation after commit acknowledges hidden generation', () async {
    final reached = Completer<void>();
    final release = Completer<void>();
    final f = _Fixture(afterCommit: () async {
      reached.complete();
      await release.future;
    });
    final pending = f.publish('g1');
    await reached.future;
    f.publisher.revoke();
    expect(f.publisher.activate(f.scope), isNull);
    release.complete();
    expect(await pending, MasterBundlePublicationOutcome.committedHidden);
    expect((await f.audit()).activeGeneration, 'g1');
    expect(f.publisher.reviewRequired, isFalse);
  });

  test('postcommit barrier failure retains committed fixture and blocks admission', () async {
    final f = _Fixture(afterCommit: () async => throw StateError('fixture fault'));
    expect(await f.publish('g1'), MasterBundlePublicationOutcome.requiresReview);
    expect((await f.audit()).activeGeneration, 'g1');
    expect(f.publisher.reviewRequired, isTrue);
    expect(f.publisher.activate(f.scope), isNull);
    expect(await f.publisher.drainAndClose(), MasterFixtureCloseOutcome.closedRequiresReview);
  });

  test('drain is shared and waits for pending callback settlement', () async {
    final f = _Fixture();
    final gate = Completer<Result<SyntheticMasterPage>>();
    f.source.onFetch = (_) => gate.future;
    final pending = f.publish('g1');
    final closing = f.publisher.drainAndClose();
    expect(identical(closing, f.publisher.drainAndClose()), isTrue);
    var closed = false;
    unawaited(closing.then((_) { closed = true; }));
    await f.source.signals.single.whenCancelled;
    expect(closed, isFalse);
    expect(f.publisher.activate(f.scope), isNull);
    gate.complete(page(f.source.requests.single));
    expect(await pending, MasterBundlePublicationOutcome.denied);
    expect(await closing, MasterFixtureCloseOutcome.closed);
    expect(f.publisher.activate(f.scope), isNull);
    await expectLater(f.audit(), throwsStateError);
  });

  test('absent pointer differs from complete observed empty', () async {
    final f = _Fixture();
    expect((await f.read() as Ok<MasterCacheReceipt?>).value, isNull);
    f.source.empty = true;
    expect(await f.publish('g1'), MasterBundlePublicationOutcome.committedCurrent);
    final receipt = await f.receipt();
    expect(receipt.isEmpty, isTrue);
    expect(receipt.coverage, MasterCoverage.completeObserved);
    final projection = f.publisher.project(f.ticket, receipt, now: anchor);
    expect(projection.status, MasterProjectionStatus.freshCandidate);
    expect(projection.bundle!.datasets.length, 4);
  });

  test('typed roundtrip reconstructs all four payload kinds and nullable fields', () async {
    final f = _Fixture();
    await f.publish('g1');
    final receipt = await f.receipt();
    expect(receipt.isEmpty, isFalse);
    expect(receipt.observedThrough, anchor);
    final bundle = f.publisher.project(f.ticket, receipt, now: anchor).bundle!;
    final org = bundle.datasets[MasterDatasetKind.organizations]!.rows.single as MasterOrganizationRow;
    final model = bundle.datasets[MasterDatasetKind.vehicleModels]!.rows.single as MasterVehicleModelRow;
    final type = bundle.datasets[MasterDatasetKind.vehicleTypes]!.rows.single as MasterVehicleTypeRow;
    final source = bundle.datasets[MasterDatasetKind.dataSources]!.rows.single as MasterDataSourceRow;
    expect(org.active, isFalse);
    expect(model.tankCapacityL, -1.25);
    expect(model.defaultLowPercent, isNull);
    expect(model.defaultReserveL, 0);
    expect(model.createdAt, anchor);
    expect(type.marker, '');
    expect(type.createdAt, isNull);
    expect(source.type, 'fixture-other');
  });

  test('freshness expires at exact explicit age and never returns stale payload', () async {
    final f = _Fixture();
    await f.publish('g1');
    final receipt = await f.receipt();
    final before = f.publisher.project(f.ticket, receipt,
        now: anchor.add(const Duration(minutes: 5, microseconds: -1)));
    expect(before.status, MasterProjectionStatus.freshCandidate);
    final at = f.publisher.project(f.ticket, receipt,
        now: anchor.add(const Duration(minutes: 5)));
    expect(at.status, MasterProjectionStatus.stale);
    expect(at.bundle, isNull);
  });

  test('no policy or nonpositive policy means unknown freshness', () async {
    for (final age in <Duration?>[null, Duration.zero, const Duration(seconds: -1)]) {
      final f = _Fixture(maximumAge: age);
      await f.publish('g1');
      final receipt = await f.receipt();
      final projection = f.publisher.project(f.ticket, receipt, now: anchor);
      expect(projection.status, MasterProjectionStatus.unknownFreshness);
      expect(projection.bundle, isNull);
    }
  });

  test('clock rollback latches uncertainty even after new read and activation', () async {
    final f = _Fixture();
    await f.publish('g1');
    final receipt = await f.receipt();
    expect(f.publisher.project(f.ticket, receipt,
        now: anchor.add(const Duration(seconds: 2))).status,
        MasterProjectionStatus.freshCandidate);
    expect(f.publisher.project(f.ticket, receipt, now: anchor).status,
        MasterProjectionStatus.unknownFreshness);
    f.ticket = f.publisher.activate(f.scope)!;
    final next = await f.receipt();
    expect(f.publisher.project(f.ticket, next,
        now: anchor.add(const Duration(seconds: 3))).bundle, isNull);
  });

  test('future observation, missing and local clock are fail closed', () async {
    for (final now in [null, anchor.toLocal(), anchor.subtract(const Duration(microseconds: 1))]) {
      final f = _Fixture();
      await f.publish('g1');
      final receipt = await f.receipt();
      expect(f.publisher.project(f.ticket, receipt, now: now).status,
          MasterProjectionStatus.unknownFreshness);
      expect(f.publisher.project(f.ticket, receipt, now: anchor).bundle, isNull);
    }
  });

  test('receipt is owner bound and superseded by reread, refresh and revoke', () async {
    final f = _Fixture();
    final other = _Fixture();
    await f.publish('g1');
    await other.publish('g1');
    final first = await f.receipt();
    expect(other.publisher.project(other.ticket, first, now: anchor).status,
        MasterProjectionStatus.denied);
    final second = await f.receipt();
    expect(f.publisher.project(f.ticket, first, now: anchor).bundle, isNull);
    await f.publish('g2', previous: 'g1');
    expect(f.publisher.project(f.ticket, second, now: anchor).bundle, isNull);
    final third = await f.receipt();
    expect(third.identity.generationId, 'g2');
    f.publisher.revoke();
    expect(f.publisher.project(f.ticket, third, now: anchor).bundle, isNull);
    expect((await f.read() as Err<MasterCacheReceipt?>).failure, const AuthorizationFailure());
  });

  test('failed refresh retains prior generation but invalidates old receipt', () async {
    final f = _Fixture();
    await f.publish('g1');
    final receipt = await f.receipt();
    f.source.onFetch = (_) => const Result.error(NetworkFailure());
    final result = await f.publisher.refreshAndPublish(
      f.ticket, generation(f.scope, 'g2'), expectedPrevious: generation(f.scope, 'g1'),
      source: f.source, clock: () => anchor,
    );
    expect(result, isA<Err<MasterBundlePublicationOutcome>>());
    expect(f.publisher.project(f.ticket, receipt, now: anchor).bundle, isNull);
    final retained = await f.receipt();
    expect(retained.identity.generationId, 'g1');
    expect(f.publisher.project(f.ticket, retained,
        now: anchor.add(const Duration(minutes: 6))).bundle, isNull);
  });

  test('new epoch never falls back to old generation and stale ticket cannot read', () async {
    final f = _Fixture();
    await f.publish('g1');
    final receipt = await f.receipt();
    final other = partition(epoch: 'epoch-b');
    final ticket = f.publisher.activate(other)!;
    expect((await f.publisher.readActive(ticket, other) as Ok<MasterCacheReceipt?>).value, isNull);
    expect((await f.read() as Err<MasterCacheReceipt?>).failure, const AuthorizationFailure());
    expect(f.publisher.project(ticket, receipt, now: anchor).bundle, isNull);
  });

  test('read settlement blocks refresh and drain discards late receipt', () async {
    final reached = Completer<void>();
    final release = Completer<void>();
    final f = _Fixture(beforeReadReturn: () async {
      reached.complete();
      await release.future;
    });
    await f.publish('g1');
    final pending = f.read();
    await reached.future;
    expect(await f.publish('g2', previous: 'g1'), MasterBundlePublicationOutcome.busy);
    expect(f.publisher.activate(f.scope), isNull);
    final closing = f.publisher.drainAndClose();
    var closed = false;
    unawaited(closing.then((_) { closed = true; }));
    expect(closed, isFalse);
    release.complete();
    expect((await pending as Err<MasterCacheReceipt?>).failure, const CancelledFailure());
    expect(await closing, MasterFixtureCloseOutcome.closed);
  });

  test('read failure blocks future admission and cannot masquerade as absence', () async {
    final f = _Fixture(beforeReadReturn: () async => throw StateError('fixture read fault'));
    await f.publish('g1');
    expect((await f.read() as Err<MasterCacheReceipt?>).failure, const StorageFailure());
    expect(f.publisher.reviewRequired, isTrue);
    expect(f.publisher.activate(f.scope), isNull);
    expect((await f.read() as Err<MasterCacheReceipt?>).failure, const StorageFailure());
    expect((await f.audit()).activeGeneration, 'g1');
  });

  test('identity and security failures block owner without deleting previous generation', () async {
    for (final failure in <Failure>[
      const AuthenticationFailure(), const AuthorizationFailure(),
      const InactiveAccountFailure(), const SecurityFailure(),
      const InvalidResponseFailure(), const StorageFailure(),
      const AuthServiceFailure(), ClientFailure(401), ClientFailure(403),
    ]) {
      final f = _Fixture();
      await f.publish('g1');
      final receipt = await f.receipt();
      f.source.onFetch = (_) => Result.error(failure);
      final result = await f.publisher.refreshAndPublish(
        f.ticket, generation(f.scope, 'g2'), expectedPrevious: generation(f.scope, 'g1'),
        source: f.source, clock: () => anchor,
      );
      expect((result as Err<MasterBundlePublicationOutcome>).failure, failure);
      expect(f.publisher.admissionFaulted, isTrue);
      expect(f.publisher.reviewRequired, isFalse);
      expect(f.publisher.activate(f.scope), isNull);
      expect(f.publisher.project(f.ticket, receipt, now: anchor).bundle, isNull);
      expect((await f.read() as Err<MasterCacheReceipt?>).failure, const AuthorizationFailure());
      expect((await f.audit()).activeGeneration, 'g1');
    }
  });

  test('late fault after revoke does not poison replacement synthetic admission', () async {
    final f = _Fixture();
    final gate = Completer<Result<SyntheticMasterPage>>();
    f.source.onFetch = (_) => gate.future;
    final pending = f.publish('g1');
    f.publisher.revoke();
    gate.complete(const Result.error(AuthenticationFailure()));
    expect(await pending, MasterBundlePublicationOutcome.denied);
    expect(f.publisher.admissionFaulted, isFalse);
    f.ticket = f.publisher.activate(f.scope)!;
    f.source.onFetch = null;
    expect(await f.publish('g1'), MasterBundlePublicationOutcome.committedCurrent);
  });

  test('refresh clock cannot regress behind prior projection high water', () async {
    final f = _Fixture();
    await f.publish('g1');
    final receipt = await f.receipt();
    expect(f.publisher.project(f.ticket, receipt,
        now: anchor.add(const Duration(seconds: 2))).status,
        MasterProjectionStatus.freshCandidate);
    final requests = f.source.requests.length;
    final result = await f.publisher.refreshAndPublish(
      f.ticket, generation(f.scope, 'g2'), expectedPrevious: generation(f.scope, 'g1'),
      source: f.source, clock: () => anchor,
    );
    expect((result as Err<MasterBundlePublicationOutcome>).failure, const SecurityFailure());
    expect(f.source.requests.length, requests);
    expect(f.publisher.admissionFaulted, isTrue);
    expect((await f.audit()).activeGeneration, 'g1');
  });

  test('projection clock cannot regress behind successful or failed staging observation', () async {
    final f = _Fixture();
    await f.publish('g1');
    f.source.onFetch = (_) => const Result.error(NetworkFailure());
    final result = await f.publisher.refreshAndPublish(
      f.ticket, generation(f.scope, 'g2'), expectedPrevious: generation(f.scope, 'g1'),
      source: f.source, clock: () => anchor.add(const Duration(seconds: 5)),
    );
    expect(result, isA<Err<MasterBundlePublicationOutcome>>());
    final retained = await f.receipt();
    expect(f.publisher.project(f.ticket, retained, now: anchor).status,
        MasterProjectionStatus.unknownFreshness);
    expect(f.publisher.project(f.ticket, retained,
        now: anchor.add(const Duration(seconds: 6))).bundle, isNull);
  });

  test('clock callback revocation cannot advance high water or start transaction', () async {
    final f = _Fixture();
    final result = await f.publisher.refreshAndPublish(
      f.ticket, generation(f.scope, 'g1'), expectedPrevious: null,
      source: f.source, clock: () {
        f.publisher.revoke();
        return anchor.add(const Duration(days: 1));
      },
    );
    expect((result as Ok<MasterBundlePublicationOutcome>).value,
        MasterBundlePublicationOutcome.denied);
    expect(f.source.requests, isEmpty);
    expect((await f.audit()).generationCount, 0);
    f.ticket = f.publisher.activate(f.scope)!;
    expect(await f.publish('g1'), MasterBundlePublicationOutcome.committedCurrent);
  });

  test('unexpected current staging error remains observable and blocks cache admission', () async {
    final f = _Fixture();
    await f.publish('g1');
    final receipt = await f.receipt();
    f.source.onFetch = (_) => throw StateError('fabricated adapter bug');
    await expectLater(f.publish('g2', previous: 'g1'), throwsStateError);
    expect(f.publisher.admissionFaulted, isTrue);
    expect(f.publisher.reviewRequired, isFalse);
    expect(f.publisher.activate(f.scope), isNull);
    expect(f.publisher.project(f.ticket, receipt, now: anchor).bundle, isNull);
    expect((await f.audit()).activeGeneration, 'g1');
  });
}
