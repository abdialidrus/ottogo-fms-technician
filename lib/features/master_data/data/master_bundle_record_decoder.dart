import '../domain/master_bundle.dart';
import '../domain/master_bundle_rows.dart';

/// Strict fixture storage projection, not a wire parser. Caller supplies
/// exact expected identity; raw values are never coerced to defaults.
abstract final class MasterBundleRecordDecoder {
  static Never _invalid() => throw const FormatException('Invalid master fixture record.');

  static T _required<T extends Object>(Map<String, Object?> row, String key) {
    final value = row[key];
    if (value is! T) _invalid();
    return value;
  }

  static T? _optional<T extends Object>(Map<String, Object?> row, String key) {
    if (!row.containsKey(key)) _invalid();
    final value = row[key];
    if (value == null) return null;
    if (value is! T) _invalid();
    return value;
  }

  static bool _flag(Map<String, Object?> row) {
    final value = _required<int>(row, 'active');
    if (value != 0 && value != 1) _invalid();
    return value == 1;
  }

  static double? _number(Map<String, Object?> row, String key) {
    final value = _optional<num>(row, key);
    if (value == null) return null;
    final converted = value.toDouble();
    if (!converted.isFinite || (value is int && BigInt.from(converted) != BigInt.from(value))) {
      _invalid();
    }
    return converted;
  }

  static DateTime _time(int value) {
    final result = DateTime.fromMicrosecondsSinceEpoch(value, isUtc: true);
    if (result.microsecondsSinceEpoch != value) _invalid();
    return result;
  }

  static DateTime? _optionalTime(Map<String, Object?> row, String key) {
    final value = _optional<int>(row, key);
    return value == null ? null : _time(value);
  }

  static void _identity(
    Map<String, Object?> row, MasterBundleIdentity identity,
    MasterDatasetKind kind,
  ) {
    final partition = identity.partition;
    if (_required<String>(row, 'store_id') != partition.binding.storeId.value ||
        _required<String>(row, 'organization_id') != partition.workspace.organizationId ||
        _required<String>(row, 'group_id') != partition.workspace.groupId ||
        _required<String>(row, 'entitlement_epoch') != partition.workspace.epoch ||
        _required<String>(row, 'generation_id') != identity.generationId ||
        _required<String>(row, 'dataset_kind') != kind.name) {
      _invalid();
    }
  }

  static MasterDatasetManifest manifest(
    Map<String, Object?> row, MasterBundleIdentity identity,
    MasterDatasetKind kind,
  ) {
    _identity(row, identity, kind);
    if (_required<String>(row, 'coverage') != MasterCoverage.completeObserved.name) {
      _invalid();
    }
    final evidence = _required<String>(row, 'evidence');
    final expected = kind == MasterDatasetKind.dataSources
        ? MasterPageEvidence.rootTotalRequestContext : MasterPageEvidence.nestedServer;
    if (evidence != expected.name) _invalid();
    return MasterDatasetManifest(
      identity: identity, kind: kind, coverage: MasterCoverage.completeObserved,
      recordCount: _required<int>(row, 'record_count'),
      expectedTotal: _required<int>(row, 'expected_total'),
      pageCount: _required<int>(row, 'page_count'),
      requestedPageSize: _required<int>(row, 'requested_page_size'),
      effectivePageSize: _required<int>(row, 'effective_page_size'),
      evidence: expected,
      observedFrom: _time(_required<int>(row, 'observed_from_us')),
      observedThrough: _time(_required<int>(row, 'observed_through_us')),
    );
  }

  static MasterBundleRow payload(
    Map<String, Object?> row, MasterBundleIdentity identity,
    MasterDatasetKind kind,
  ) {
    _identity(row, identity, kind);
    final id = _required<String>(row, 'record_id');
    return switch (kind) {
      MasterDatasetKind.organizations => MasterOrganizationRow(
        id: id, name: _required<String>(row, 'name'),
        code: _required<String>(row, 'code'), active: _flag(row),
      ),
      MasterDatasetKind.vehicleModels => MasterVehicleModelRow(
        id: id, brand: _required<String>(row, 'brand'),
        model: _required<String>(row, 'model'), active: _flag(row),
        tankCapacityL: _number(row, 'tank_capacity_l'),
        defaultLowPercent: _number(row, 'default_low_percent'),
        defaultReserveL: _number(row, 'default_reserve_l'),
        createdAt: _optionalTime(row, 'created_at_us'),
      ),
      MasterDatasetKind.vehicleTypes => MasterVehicleTypeRow(
        id: id, code: _required<String>(row, 'code'),
        name: _required<String>(row, 'name'), active: _flag(row),
        marker: _optional<String>(row, 'marker'),
        createdAt: _optionalTime(row, 'created_at_us'),
      ),
      MasterDatasetKind.dataSources => MasterDataSourceRow(
        id: id, name: _required<String>(row, 'name'),
        code: _required<String>(row, 'code'), type: _required<String>(row, 'source_type'),
        createdAt: _optionalTime(row, 'created_at_us'),
      ),
    };
  }
}
