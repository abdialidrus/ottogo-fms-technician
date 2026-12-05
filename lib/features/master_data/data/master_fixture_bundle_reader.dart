import 'package:drift/drift.dart';

import '../domain/master_bundle.dart';
import '../domain/master_bundle_rows.dart';
import 'master_bundle_database.dart';
import 'master_bundle_record_decoder.dart';

/// Shared structural reconstruction for isolated fixture reads and writes.
/// Caller owns the transaction, binding check and current-admission guard.
/// Not a standalone store or authorization API.
abstract final class MasterFixtureBundleReader {
  static const _scopePredicate = 'store_id = ? AND organization_id = ? '
      'AND group_id = ? AND entitlement_epoch = ?';
  static const _generationPredicate = '$_scopePredicate AND generation_id = ?';

  static List<String> _scopeKey(MasterBundlePartition partition) => [
    partition.binding.storeId.value, partition.workspace.organizationId,
    partition.workspace.groupId, partition.workspace.epoch,
  ];

  static String _payloadTable(MasterDatasetKind kind) => switch (kind) {
    MasterDatasetKind.organizations => 'master_organization_records',
    MasterDatasetKind.vehicleModels => 'master_vehicle_model_records',
    MasterDatasetKind.vehicleTypes => 'master_vehicle_type_records',
    MasterDatasetKind.dataSources => 'master_data_source_records',
  };

  static Future<int> _countRows(
    MasterBundleDatabase db, String table, String predicate, List<String> key,
  ) async {
    // Internal calls only use fixed schema table names and predicates.
    final row = await db.customSelect(
      'SELECT COUNT(*) AS n FROM $table WHERE $predicate',
      variables: key.map(Variable<String>.new).toList(),
    ).getSingle();
    final value = row.data['n'];
    if (value is! int || value < 0) throw StateError('Invalid fixture count.');
    return value;
  }

  static Future<MasterBundle> reconstruct(
    MasterBundleDatabase db, MasterBundleIdentity identity,
    {required void Function() guard},
  ) async {
    guard();
    if (identity.partition.binding != MasterBundleDatabase.fixtureBinding) {
      throw StateError('Foreign master fixture binding.');
    }
    final gen = [..._scopeKey(identity.partition), identity.generationId];
    if (await _countRows(db, 'master_bundle_generations', _generationPredicate, gen) != 1) {
      throw StateError('Missing master fixture generation.');
    }
    guard();
    final manifestRows = await db.customSelect(
      'SELECT * FROM master_dataset_manifests WHERE $_generationPredicate LIMIT 5',
      variables: gen.map(Variable<String>.new).toList(),
    ).get();
    guard();
    if (manifestRows.length != MasterDatasetKind.values.length) {
      throw StateError('Incomplete master fixture manifests.');
    }
    final observations = <MasterDatasetObservation>[];
    var bytes = 0;
    for (final kind in MasterDatasetKind.values) {
      final raw = manifestRows.singleWhere((row) => row.data['dataset_kind'] == kind.name);
      final manifest = MasterBundleRecordDecoder.manifest(raw.data, identity, kind);
      final table = _payloadTable(kind);
      final count = await _countRows(db, table, _generationPredicate, gen);
      guard();
      if (count != manifest.recordCount) {
        throw StateError('Master fixture payload count mismatch.');
      }
      final rows = <MasterBundleRow>[];
      // Local query batches, not a new server pagination contract.
      while (rows.length < count) {
        final remaining = count - rows.length;
        final size = remaining < 50 ? remaining : 50;
        final batch = await db.customSelect(
          'SELECT * FROM $table WHERE $_generationPredicate '
          'ORDER BY record_id LIMIT ? OFFSET ?',
          variables: [...gen.map(Variable<String>.new),
            Variable<int>(size), Variable<int>(rows.length)],
        ).get();
        guard();
        if (batch.length != size) {
          throw StateError('Master fixture read count mismatch.');
        }
        for (final raw in batch) {
          final row = MasterBundleRecordDecoder.payload(raw.data, identity, kind);
          bytes += row.logicalBytes;
          if (bytes > MasterBundleLimits.maxLogicalPayloadBytes) {
            throw StateError('Master fixture read budget exceeded.');
          }
          rows.add(row);
        }
      }
      observations.add(MasterDatasetObservation(manifest: manifest, rows: rows));
    }
    final reconstructed = MasterBundle(identity: identity, datasets: observations);
    guard();
    return reconstructed;
  }
}
