import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_models.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/master_bundle.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/master_bundle_rows.dart';

AccountStoreIdentity owner({
  String account = 'synthetic-master-a',
  String base = 'https://master-fixture.example.invalid/api/',
  StorageEnvironment environment = StorageEnvironment.development,
}) => AccountStoreIdentity(
  environment: environment, apiBase: Uri.parse(base), accountId: account,
);

MasterBundleIdentity identity({
  AccountStoreIdentity? account,
  AccountStoreIdentity? workspaceOwner,
  String store = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  String org = 'org-a',
  String group = 'group-a',
  String epoch = 'epoch-a',
  String generation = 'generation-a',
}) {
  final selected = account ?? owner();
  return MasterBundleIdentity(
    partition: MasterBundlePartition(
      binding: AccountStoreBinding(owner: selected, storeId: StoreId(store)),
      workspace: WorkspaceIdentity(
        owner: workspaceOwner ?? selected, organizationId: org,
        groupId: group, epoch: epoch,
      ),
    ), generationId: generation,
  );
}

final anchor = DateTime.utc(2026, 1, 1);

MasterDatasetManifest manifest(
  MasterBundleIdentity id,
  MasterDatasetKind kind, {
  int total = 0,
  int? count,
  int? requested,
  int? effective,
  int? pages,
  MasterCoverage coverage = MasterCoverage.completeObserved,
  MasterPageEvidence? evidence,
  DateTime? from,
  DateTime? through,
}) {
  final root = kind == MasterDatasetKind.dataSources;
  final size = requested ?? (root ? 10 : 50);
  final limit = effective ?? size;
  return MasterDatasetManifest(
    identity: id, kind: kind, coverage: coverage,
    recordCount: count ?? total, expectedTotal: total,
    pageCount: pages ?? (total == 0 || limit < 1 ? 1 : (total + limit - 1) ~/ limit),
    requestedPageSize: size, effectivePageSize: limit,
    evidence: evidence ?? (root ? MasterPageEvidence.rootTotalRequestContext :
      MasterPageEvidence.nestedServer),
    observedFrom: from ?? anchor, observedThrough: through ?? anchor,
  );
}

MasterOrganizationRow orgRow(String id, {String name = 'Fixture'}) =>
    MasterOrganizationRow(id: id, name: name, code: 'ORG', active: false);

MasterDatasetObservation dataset(
  MasterBundleIdentity id, MasterDatasetKind kind, {
  List<MasterBundleRow> rows = const [],
  DateTime? from, DateTime? through,
}) => MasterDatasetObservation(
  manifest: manifest(id, kind, total: rows.length, from: from, through: through),
  rows: rows,
);

List<MasterDatasetObservation> emptyDatasets(MasterBundleIdentity id) =>
    MasterDatasetKind.values.map((kind) => dataset(id, kind)).toList();

void main() {
  test('exact identity includes store, workspace, owner and generation', () {
    final id = identity();
    expect(id, identity());
    expect(id.hashCode, identity().hashCode);
    for (final other in [
      identity(account: owner(account: 'synthetic-master-b')),
      identity(store: 'b' * 32), identity(org: 'org-b'),
      identity(group: 'group-b'), identity(epoch: 'epoch-b'),
      identity(generation: 'generation-b'),
    ]) {
      expect(id, isNot(other));
    }
    expect(id.toString(), 'MasterBundleIdentity(redacted)');
  });

  test('nonfixture and mismatched owner partitions are rejected', () {
    for (final account in [
      owner(account: 'actual-account'),
      owner(base: 'https://other.example.invalid/api/'),
      owner(environment: StorageEnvironment.staging),
    ]) {
      expect(() => identity(account: account), throwsArgumentError);
    }
    expect(() => identity(workspaceOwner: owner(account: 'synthetic-master-b')),
        throwsArgumentError);
  });

  test('invalid generation and row identifiers are not normalized', () {
    for (final value in ['', '*', '.', '..', 'a/b', ' A', 'a\n', 'a' * 129]) {
      expect(() => identity(generation: value), throwsArgumentError);
      expect(() => orgRow(value), throwsArgumentError);
    }
    expect(orgRow('A').id, 'A');
    expect(orgRow('a').id, 'a');
  });

  test('minimal typed payload preserves false, null, finite references and open type', () {
    final id = identity();
    final model = MasterVehicleModelRow(
      id: 'model', brand: 'Fixture', model: 'M', active: false,
      tankCapacityL: -1.25, defaultLowPercent: null, defaultReserveL: 0,
      createdAt: anchor,
    );
    final type = MasterVehicleTypeRow(
      id: 'type', code: 'T', name: 'Fixture', active: false, marker: '',
    );
    final source = MasterDataSourceRow(
      id: 'source', code: 'S', name: 'Fixture', type: 'unknown-fixture-type',
    );
    final bundle = MasterBundle(identity: id, datasets: [
      dataset(id, MasterDatasetKind.organizations, rows: [orgRow('org')]),
      dataset(id, MasterDatasetKind.vehicleModels, rows: [model]),
      dataset(id, MasterDatasetKind.vehicleTypes, rows: [type]),
      dataset(id, MasterDatasetKind.dataSources, rows: [source]),
    ]);
    expect(bundle.datasets.length, 4);
    expect(model.active, isFalse);
    expect(model.tankCapacityL, -1.25);
    expect(model.defaultLowPercent, isNull);
    expect(model.defaultReserveL, 0);
    expect(type.marker, '');
    expect(source.type, 'unknown-fixture-type');
    expect(bundle.logicalBytes, greaterThan(0));
  });

  test('reject blank, control characters and oversized UTF-8 text', () {
    for (final text in ['', '  ', 'a\u0000', 'a' * 1025, 'é' * 513]) {
      expect(() => orgRow('org', name: text), throwsArgumentError);
    }
    expect(orgRow('org', name: 'é' * 512).name.length, 512);
  });

  test('nonfinite reference values and local timestamps are rejected', () {
    for (final number in [double.nan, double.infinity, double.negativeInfinity]) {
      expect(() => MasterVehicleModelRow(
        id: 'model', brand: 'B', model: 'M', active: true,
        tankCapacityL: number,
      ), throwsArgumentError);
    }
    expect(() => MasterDataSourceRow(
      id: 'source', name: 'S', code: 'S', type: 'fixture',
      createdAt: anchor.toLocal(),
    ), throwsArgumentError);
  });

  test('manifest distinguishes nested effective clamp from root request context', () {
    final id = identity();
    final nested = manifest(id, MasterDatasetKind.vehicleModels,
        total: 51, effective: 25);
    expect(nested.pageCount, 3);
    expect(nested.evidence, MasterPageEvidence.nestedServer);
    final root = manifest(id, MasterDatasetKind.dataSources, total: 2000);
    expect(root.pageCount, 200);
    expect(root.evidence, MasterPageEvidence.rootTotalRequestContext);
    expect(() => manifest(id, MasterDatasetKind.dataSources, effective: 5),
        throwsArgumentError);
    expect(() => manifest(id, MasterDatasetKind.dataSources,
        evidence: MasterPageEvidence.nestedServer), throwsArgumentError);
    expect(() => manifest(id, MasterDatasetKind.vehicleTypes, effective: 51),
        throwsArgumentError);
  });

  test('manifest enforces page and record budget and exact count', () {
    final id = identity();
    const kind = MasterDatasetKind.organizations;
    expect(manifest(id, kind, total: 10000).pageCount, 200);
    for (final build in <MasterDatasetManifest Function()>[
      () => manifest(id, kind, total: 10001),
      () => manifest(id, kind, total: 1, count: 0),
      () => manifest(id, kind, total: -1),
      () => manifest(id, kind, total: 51, pages: 1),
      () => manifest(id, kind, total: 0, pages: 0),
      () => manifest(id, kind, requested: 25),
      () => manifest(id, kind, total: 201, effective: 1),
      () => manifest(id, MasterDatasetKind.dataSources, total: 2001),
    ]) {
      expect(build, throwsArgumentError);
    }
  });

  test('partial, unknown and reversed or non-UTC observation are denied', () {
    final id = identity();
    const kind = MasterDatasetKind.organizations;
    for (final coverage in [MasterCoverage.unknown, MasterCoverage.partial]) {
      expect(() => manifest(id, kind, coverage: coverage), throwsArgumentError);
    }
    expect(() => manifest(id, kind, from: anchor.add(const Duration(seconds: 1))),
        throwsArgumentError);
    expect(() => manifest(id, kind, from: anchor.toLocal()), throwsArgumentError);
  });

  test('payload count, duplicate ID and wrong dataset kind fail closed', () {
    final id = identity();
    final m = manifest(id, MasterDatasetKind.organizations, total: 2);
    for (final rows in <List<MasterBundleRow>>[
      [orgRow('a')], [orgRow('a'), orgRow('a')],
      [orgRow('a'), orgRow('b'), orgRow('c')],
      [orgRow('a'), MasterDataSourceRow(
        id: 'b', name: 'Fixture', code: 'S', type: 'fixture',
      )],
    ]) {
      expect(() => MasterDatasetObservation(manifest: m, rows: rows),
          throwsArgumentError);
    }
  });

  test('empty observed bundle is not a missing dataset or zero-page observation', () {
    final id = identity();
    final all = emptyDatasets(id);
    final bundle = MasterBundle(identity: id, datasets: all);
    expect(bundle.datasets.values.every((d) =>
        d.rows.isEmpty && d.manifest.pageCount == 1), isTrue);
    expect(bundle.logicalBytes, 0);
    expect(() => MasterBundle(identity: id, datasets: all.take(3)),
        throwsArgumentError);
    expect(() => MasterBundle(identity: id, datasets: [all.first, ...all]),
        throwsArgumentError);
  });

  test('mixed generation, account, store, group and epoch cannot form bundle', () {
    final id = identity();
    for (final foreign in [
      identity(generation: 'generation-b'), identity(store: 'b' * 32),
      identity(account: owner(account: 'synthetic-master-b')),
      identity(org: 'org-b'), identity(group: 'group-b'), identity(epoch: 'epoch-b'),
    ]) {
      final all = emptyDatasets(id);
      all[3] = dataset(foreign, MasterDatasetKind.dataSources);
      expect(() => MasterBundle(identity: id, datasets: all), throwsArgumentError);
    }
  });

  test('out-of-order and overlapping dataset observations are denied', () {
    final id = identity();
    final all = emptyDatasets(id);
    expect(() => MasterBundle(identity: id, datasets: all.reversed), throwsArgumentError);
    all[0] = dataset(id, MasterDatasetKind.organizations,
        through: anchor.add(const Duration(seconds: 1)));
    expect(() => MasterBundle(identity: id, datasets: all), throwsArgumentError);
  });

  test('defensive copies preserve original rows and bundle membership', () {
    final id = identity();
    final rows = <MasterBundleRow>[orgRow('a')];
    final all = emptyDatasets(id);
    all[0] = dataset(id, MasterDatasetKind.organizations, rows: rows);
    final bundle = MasterBundle(identity: id, datasets: all);
    rows.clear();
    all.clear();
    expect(bundle.datasets.length, 4);
    final observed = bundle.datasets[MasterDatasetKind.organizations]!;
    expect(observed.rows.single.id, 'a');
    expect(() => observed.rows.clear(), throwsUnsupportedError);
    expect(() => bundle.datasets.clear(), throwsUnsupportedError);
  });

  test('logical byte budget applies across all four datasets', () {
    final id = identity();
    final label = 'x' * 1024;
    final orgs = List<MasterBundleRow>.generate(2500, (i) =>
      MasterOrganizationRow(id: 'org-$i', name: label, code: label, active: true));
    final models = List<MasterBundleRow>.generate(2500, (i) =>
      MasterVehicleModelRow(id: 'model-$i', brand: label, model: label, active: true));
    final all = emptyDatasets(id);
    all[0] = dataset(id, MasterDatasetKind.organizations, rows: orgs);
    all[1] = dataset(id, MasterDatasetKind.vehicleModels, rows: models);
    expect(all[0].logicalBytes, lessThan(MasterBundleLimits.maxLogicalPayloadBytes));
    expect(all[1].logicalBytes, lessThan(MasterBundleLimits.maxLogicalPayloadBytes));
    expect(() => MasterBundle(identity: id, datasets: all), throwsArgumentError);
  });

  test('oversized single dataset is rejected during bounded copy', () {
    final id = identity();
    final label = 'x' * 1024;
    final rows = List<MasterBundleRow>.generate(4500, (i) =>
      MasterOrganizationRow(id: 'org-$i', name: label, code: label, active: true));
    expect(() => dataset(id, MasterDatasetKind.organizations, rows: rows),
        throwsArgumentError);
  });
}
