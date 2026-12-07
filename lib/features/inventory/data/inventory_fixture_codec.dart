import '../domain/inventory_candidate_generation.dart';
import '../domain/inventory_candidate_limits.dart';
import '../domain/inventory_candidate_rows.dart';

/// Strict fixture-only scalar reconstruction. No coercion of missing fields.
abstract final class InventoryFixtureCodec {
  static Never invalid() => throw const FormatException('Invalid inventory fixture record.');

  static T requiredValue<T extends Object>(Map<String, Object?> row, String key) {
    final value = row[key];
    if (value is! T) invalid();
    return value;
  }

  static T? optional<T extends Object>(Map<String, Object?> row, String key) {
    if (!row.containsKey(key)) invalid();
    final value = row[key];
    if (value == null) return null;
    if (value is! T) invalid();
    return value;
  }

  static bool flag(Map<String, Object?> row, String key) {
    final value = requiredValue<int>(row, key);
    if (value != 0 && value != 1) invalid();
    return value == 1;
  }

  static bool? optionalFlag(Map<String, Object?> row, String key) =>
      optional<int>(row, key) == null ? null : flag(row, key);

  static double? number(Map<String, Object?> row, String key) {
    final value = optional<num>(row, key);
    if (value == null) return null;
    final result = value.toDouble();
    if (!result.isFinite ||
        (value is int && BigInt.from(result) != BigInt.from(value))) invalid();
    return result;
  }

  static DateTime time(int micros) {
    if (micros < -8640000000000000000 || micros > 8640000000000000000) invalid();
    final result = DateTime.fromMicrosecondsSinceEpoch(micros, isUtc: true);
    if (result.microsecondsSinceEpoch != micros) invalid();
    return result;
  }

  static DateTime? optionalTime(Map<String, Object?> row, String key) {
    final value = optional<int>(row, key);
    return value == null ? null : time(value);
  }

  static List<String> scopeKey(InventoryCandidatePartition p) => [
    p.binding.storeId.value, p.workspace.organizationId,
    p.workspace.groupId, p.workspace.epoch,
  ];
  static List<String> kindKey(InventoryCandidatePartition p, InventoryGenerationKind kind) =>
      [...scopeKey(p), kind.name];
  static List<String> generationKey(InventoryGenerationIdentity id) =>
      [...kindKey(id.partition, id.kind), id.generationId];

  static const keyColumns = [
    'store_id', 'organization_id', 'group_id', 'entitlement_epoch',
    'inventory_kind', 'generation_id',
  ];

  static void identity(Map<String, Object?> row, InventoryGenerationIdentity id) {
    final expected = generationKey(id);
    for (var i = 0; i < keyColumns.length; i++) {
      if (requiredValue<String>(row, keyColumns[i]) != expected[i]) invalid();
    }
  }

  static String recordId(Map<String, Object?> row, InventoryGenerationIdentity id) {
    identity(row, id);
    return InventoryCandidateLimits.id(requiredValue<String>(row, 'record_id'));
  }

  static InventoryObservationInterval _interval(
    Map<String, Object?> row, String from, String through,
  ) => InventoryObservationInterval(
    from: time(requiredValue<int>(row, from)),
    through: time(requiredValue<int>(row, through)),
  );

  static InventoryVehicleManifest vehicleManifest(
    Map<String, Object?> row, InventoryGenerationIdentity id,
  ) {
    identity(row, id);
    if (requiredValue<String>(row, 'coverage') != InventoryCoverage.completeObserved.name ||
        requiredValue<int>(row, 'requested_page_size') != InventoryCandidateLimits.vehiclePageSize) invalid();
    return InventoryVehicleManifest(identity: id,
      interval: _interval(row, 'observed_from_us', 'observed_through_us'),
      expectedTotal: requiredValue<int>(row, 'expected_total'),
      recordCount: requiredValue<int>(row, 'record_count'),
      pageCount: requiredValue<int>(row, 'page_count'),
      effectivePageSize: requiredValue<int>(row, 'effective_page_size'));
  }

  static InventoryGpsManifest gpsManifest(
    Map<String, Object?> row, InventoryGenerationIdentity id,
  ) {
    identity(row, id);
    if (requiredValue<String>(row, 'coverage') != InventoryCoverage.unverified.name ||
        requiredValue<int>(row, 'requested_page_size') != InventoryCandidateLimits.gpsPageSize) invalid();
    return InventoryGpsManifest(identity: id,
      listInterval: _interval(row, 'list_from_us', 'list_through_us'),
      unassignedInterval: _interval(row, 'unassigned_from_us', 'unassigned_through_us'),
      recordCount: requiredValue<int>(row, 'record_count'),
      pageCount: requiredValue<int>(row, 'page_count'),
      unassignedCount: requiredValue<int>(row, 'unassigned_count'),
      observedTerminalEmpty: flag(row, 'terminal_empty'));
  }

  static InventoryLabelReference? _reference(Map<String, Object?> row, String prefix) {
    final id = optional<String>(row, '${prefix}_id');
    final label = optional<String>(row, '${prefix}_label');
    if (id == null && label != null) invalid();
    return id == null ? null : InventoryLabelReference(id: id, label: label);
  }

  static InventoryVehicleRow vehicle(Map<String, Object?> row,
    InventoryGenerationIdentity id, List<String> groups,
  ) {
    final key = recordId(row, id);
    final linkedId = optional<String>(row, 'linked_device_id');
    final external = optional<String>(row, 'linked_external_id');
    if (linkedId == null && external != null) invalid();
    return InventoryVehicleRow(id: key,
      organizationId: id.partition.workspace.organizationId,
      groupIds: groups, active: flag(row, 'active'),
      plateNumber: optional<String>(row, 'plate_number'),
      name: optional<String>(row, 'name'), vin: optional<String>(row, 'vin'),
      gpsPlacement: optional<String>(row, 'gps_placement'),
      fuelSource: optional<String>(row, 'fuel_source'),
      type: _reference(row, 'type'), model: _reference(row, 'model'),
      device: linkedId == null ? null : InventoryDeviceLink(id: linkedId, externalId: external),
      createdAt: optionalTime(row, 'created_at_us'), updatedAt: optionalTime(row, 'updated_at_us'),
      meter: InventoryMeterReference(vehicleId: key,
        hourMeter: number(row, 'hour_meter'),
        hourMeterUpdatedAt: optionalTime(row, 'hour_meter_updated_at_us'),
        odometerBaseKm: number(row, 'odometer_base_km'),
        hourMeterBase: number(row, 'hour_meter_base'),
        currentOdometerKm: number(row, 'current_odometer_km'),
        deviceDistanceBaseKm: number(row, 'device_distance_base_km'),
        odometerSource: optional<String>(row, 'odometer_source'),
        updatedAt: optionalTime(row, 'meter_updated_at_us')));
  }

  static InventoryGpsRow gps(Map<String, Object?> row, InventoryGenerationIdentity id) =>
      InventoryGpsRow(id: recordId(row, id), active: flag(row, 'active'),
        group: InventoryGpsGroup(id: id.partition.workspace.groupId,
          organizationId: id.partition.workspace.organizationId,
          active: flag(row, 'matching_group_active')),
        externalId: optional<String>(row, 'external_id'),
        dataSourceId: optional<String>(row, 'data_source_id'),
        simNumber: optional<String>(row, 'sim_number'),
        model: optional<String>(row, 'model'), protocol: optional<String>(row, 'protocol'),
        isPlugAndPlay: optionalFlag(row, 'is_plug_and_play'),
        createdAt: optionalTime(row, 'created_at_us'), updatedAt: optionalTime(row, 'updated_at_us'));

  static int? micros(DateTime? time) => time?.microsecondsSinceEpoch;
  static int? bit(bool? value) => value == null ? null : (value ? 1 : 0);

  // Explicit column maps shared by write and readback comparison.
  static Map<String, Object?> vehicleFields(InventoryVehicleRow row) => {
    'record_id': row.id, 'active': bit(row.active), 'plate_number': row.plateNumber,
    'name': row.name, 'vin': row.vin, 'gps_placement': row.gpsPlacement, 'fuel_source': row.fuelSource,
    'type_id': row.type?.id, 'type_label': row.type?.label,
    'model_id': row.model?.id, 'model_label': row.model?.label,
    'linked_device_id': row.device?.id, 'linked_external_id': row.device?.externalId,
    'created_at_us': micros(row.createdAt), 'updated_at_us': micros(row.updatedAt),
    'hour_meter': row.meter.hourMeter, 'hour_meter_updated_at_us': micros(row.meter.hourMeterUpdatedAt),
    'odometer_base_km': row.meter.odometerBaseKm, 'hour_meter_base': row.meter.hourMeterBase,
    'current_odometer_km': row.meter.currentOdometerKm,
    'device_distance_base_km': row.meter.deviceDistanceBaseKm,
    'odometer_source': row.meter.odometerSource, 'meter_updated_at_us': micros(row.meter.updatedAt),
  };
  static Map<String, Object?> gpsFields(InventoryGpsRow row) => {
    'record_id': row.id, 'active': bit(row.active), 'matching_group_active': bit(row.group.active),
    'external_id': row.externalId, 'data_source_id': row.dataSourceId,
    'sim_number': row.simNumber, 'model': row.model, 'protocol': row.protocol,
    'is_plug_and_play': bit(row.isPlugAndPlay),
    'created_at_us': micros(row.createdAt), 'updated_at_us': micros(row.updatedAt),
  };
  static Map<String, Object?> manifestFields(InventoryCandidateGeneration value) => switch (value) {
    InventoryVehicleGeneration v => {
      'coverage': v.coverage.name, 'expected_total': v.manifest.expectedTotal,
      'record_count': v.manifest.recordCount, 'page_count': v.manifest.pageCount,
      'requested_page_size': v.manifest.requestedPageSize, 'effective_page_size': v.manifest.effectivePageSize,
      'observed_from_us': micros(v.observedFrom), 'observed_through_us': micros(v.observedThrough),
    },
    InventoryGpsGeneration g => {
      'coverage': g.coverage.name, 'record_count': g.manifest.recordCount,
      'page_count': g.manifest.pageCount, 'requested_page_size': g.manifest.requestedPageSize,
      'terminal_empty': bit(g.manifest.observedTerminalEmpty), 'unassigned_count': g.manifest.unassignedCount,
      'list_from_us': micros(g.manifest.listInterval.from),
      'list_through_us': micros(g.manifest.listInterval.through),
      'unassigned_from_us': micros(g.manifest.unassignedInterval.from),
      'unassigned_through_us': micros(g.manifest.unassignedInterval.through),
    },
  };

  static void _equal(Map<String, Object?> left, Map<String, Object?> right) {
    if (left.length != right.length ||
        left.entries.any((e) => !right.containsKey(e.key) || right[e.key] != e.value)) invalid();
  }

  /// Compare canonical typed values by exact record identity, not SQL order.
  /// Numeric equality is semantic (not IEEE sign-bit equality for zero).
  static void requireEquivalent(InventoryCandidateGeneration staged, InventoryCandidateGeneration read) {
    if (staged.identity != read.identity || staged.logicalBytes != read.logicalBytes) invalid();
    _equal(manifestFields(staged), manifestFields(read));
    if (staged is InventoryVehicleGeneration && read is InventoryVehicleGeneration) {
      final byId = {for (final row in read.rows) row.id: row};
      if (byId.length != staged.rows.length) invalid();
      for (final row in staged.rows) {
        final stored = byId[row.id];
        if (stored == null || row.groupIds.length != stored.groupIds.length) invalid();
        _equal(vehicleFields(row), vehicleFields(stored));
        for (var i = 0; i < row.groupIds.length; i++) {
          if (row.groupIds[i] != stored.groupIds[i]) invalid();
        }
      }
    } else if (staged is InventoryGpsGeneration && read is InventoryGpsGeneration) {
      final byId = {for (final row in read.rows) row.id: row};
      if (byId.length != staged.rows.length) invalid();
      for (final row in staged.rows) {
        final stored = byId[row.id];
        if (stored == null) invalid();
        _equal(gpsFields(row), gpsFields(stored));
      }
      _equal({for (final e in staged.unassigned) e.deviceId: e.active},
          {for (final e in read.unassigned) e.deviceId: e.active});
    } else {
      invalid();
    }
  }
}
