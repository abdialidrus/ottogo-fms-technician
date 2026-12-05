import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_models.dart';
import 'package:ottogo_fms_technician/features/master_data/data/master_bundle_record_decoder.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/master_bundle.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/master_bundle_rows.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/master_freshness.dart';

final owner = AccountStoreIdentity(
  environment: StorageEnvironment.development,
  apiBase: Uri.parse('https://master-fixture.example.invalid/api/'),
  accountId: 'synthetic-master-a',
);
final identity = MasterBundleIdentity(
  partition: MasterBundlePartition(
    binding: AccountStoreBinding(owner: owner, storeId: StoreId('a' * 32)),
    workspace: WorkspaceIdentity(owner: owner, organizationId: 'org-a',
        groupId: 'group-a', epoch: 'epoch-a'),
  ), generationId: 'g1',
);

Map<String, Object?> key(MasterDatasetKind kind) => {
  'store_id': 'a' * 32, 'organization_id': 'org-a', 'group_id': 'group-a',
  'entitlement_epoch': 'epoch-a', 'generation_id': 'g1', 'dataset_kind': kind.name,
};
Map<String, Object?> manifest(MasterDatasetKind kind) => {
  ...key(kind), 'coverage': 'completeObserved', 'record_count': 0,
  'expected_total': 0, 'page_count': 1,
  'requested_page_size': kind == MasterDatasetKind.dataSources ? 10 : 50,
  'effective_page_size': kind == MasterDatasetKind.dataSources ? 10 : 50,
  'evidence': kind == MasterDatasetKind.dataSources ? 'rootTotalRequestContext' : 'nestedServer',
  'observed_from_us': 1000001, 'observed_through_us': 1000002,
};

void main() {
  test('strict storage identity rejects wrong scope or generation in manifest and row', () {
    const kind = MasterDatasetKind.organizations;
    for (final column in key(kind).keys) {
      expect(() => MasterBundleRecordDecoder.manifest(
        {...manifest(kind), column: 'foreign'}, identity, kind), throwsFormatException);
      expect(() => MasterBundleRecordDecoder.payload(
        {...key(kind), 'record_id': 'a', 'name': 'Fixture', 'code': 'A',
          'active': 1, column: 'foreign'}, identity, kind), throwsFormatException);
    }
  });

  test('malformed manifest storage types and unknown coverage are rejected', () {
    const kind = MasterDatasetKind.organizations;
    for (final patch in <Map<String, Object?>>[
      {'record_count': 0.0}, {'page_count': '1'}, {'coverage': 'partial'},
      {'evidence': 'rootTotalRequestContext'}, {'observed_from_us': 1.0},
    ]) {
      expect(() => MasterBundleRecordDecoder.manifest(
        {...manifest(kind), ...patch}, identity, kind), throwsFormatException);
    }
    expect(() => MasterBundleRecordDecoder.manifest(
      {...manifest(kind), 'expected_total': 1}, identity, kind), throwsArgumentError);
  });

  test('strict flag and nullable numeric fields reject coercion and missing key', () {
    const kind = MasterDatasetKind.vehicleModels;
    final record = <String, Object?>{
      ...key(kind), 'record_id': 'm', 'brand': 'B', 'model': 'M', 'active': 0,
      'tank_capacity_l': -1.25, 'default_low_percent': null,
      'default_reserve_l': 0, 'created_at_us': 1000001,
    };
    final row = MasterBundleRecordDecoder.payload(record, identity, kind) as MasterVehicleModelRow;
    expect(row.createdAt!.microsecondsSinceEpoch, 1000001);
    expect(row.createdAt!.isUtc, isTrue);
    expect(row.defaultLowPercent, isNull);
    for (final patch in <Map<String, Object?>>[
      {'active': true}, {'active': 1.0}, {'active': 2},
      {'tank_capacity_l': '1'}, {'tank_capacity_l': double.infinity},
      {'created_at_us': 1000001.0},
    ]) {
      expect(() => MasterBundleRecordDecoder.payload(
        {...record, ...patch}, identity, kind), throwsFormatException);
    }
    expect(() => MasterBundleRecordDecoder.payload(
      {...record}..remove('default_low_percent'), identity, kind), throwsFormatException);
  });

  test('decoded rows still satisfy domain text and identifier bounds', () {
    const kind = MasterDatasetKind.organizations;
    final raw = {...key(kind), 'record_id': 'a', 'name': 'Fixture', 'code': 'A', 'active': 1};
    expect(() => MasterBundleRecordDecoder.payload(
      {...raw, 'name': 'é' * 513}, identity, kind), throwsArgumentError);
    expect(() => MasterBundleRecordDecoder.payload(
      {...raw, 'record_id': '*'}, identity, kind), throwsArgumentError);
  });

  test('freshness uses oldest observation start, not most recent end', () {
    final observations = MasterDatasetKind.values.map((kind) {
      final from = 1000000 + kind.index * 1000000;
      return MasterDatasetObservation(
        manifest: MasterBundleRecordDecoder.manifest({
          ...manifest(kind), 'observed_from_us': from,
          'observed_through_us': from + 1,
        }, identity, kind), rows: [],
      );
    });
    final bundle = MasterBundle(identity: identity, datasets: observations);
    expect(MasterFreshnessPolicy.evaluate(bundle,
      now: DateTime.fromMicrosecondsSinceEpoch(5000000, isUtc: true),
      fixtureMaximumAge: const Duration(seconds: 4),
    ), MasterFreshness.stale);
    expect(MasterFreshnessPolicy.evaluate(bundle,
      now: bundle.observedThrough, fixtureMaximumAge: const Duration(seconds: 4),
    ), MasterFreshness.freshCandidate);
  });
}
