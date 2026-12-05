import 'dart:convert';

/// Fixture limits, not backend field constraints or physical DB size limits.
abstract final class MasterBundleLimits {
  static const maxPages = 200;
  static const maxRecordsPerDataset = 10000;
  static const maxTextBytes = 1024;
  static const maxLogicalPayloadBytes = 8 * 1024 * 1024;

  static String identifier(String value) {
    final match = RegExp(r'^[A-Za-z0-9._~-]{1,128}$').firstMatch(value);
    if (match == null || match.end != value.length ||
        value == '.' || value == '..') {
      throw ArgumentError('Invalid candidate identifier.');
    }
    return value;
  }

  static String text(String value, {bool optional = false}) {
    if ((!optional && value.trim().isEmpty) ||
        value.length > maxTextBytes ||
        value.codeUnits.any((unit) => unit < 32 || unit == 127) ||
        utf8.encode(value).length > maxTextBytes ||
        utf8.decode(utf8.encode(value)) != value) {
      throw ArgumentError('Invalid candidate reference text.');
    }
    return value;
  }

  static double? number(double? value) {
    if (value != null && !value.isFinite) {
      throw ArgumentError('Invalid candidate reference number.');
    }
    return value;
  }

  static DateTime? timestamp(DateTime? value) {
    if (value != null && !value.isUtc) {
      throw ArgumentError('Candidate timestamp must be UTC.');
    }
    return value;
  }
}

enum MasterDatasetKind { organizations, vehicleModels, vehicleTypes, dataSources }

/// Closed immutable projection. No raw wire body, token, user list, logo,
/// organization configuration/deactivation reason, or arbitrary fields.
sealed class MasterBundleRow {
  MasterBundleRow(String id) : id = MasterBundleLimits.identifier(id);

  final String id;
  MasterDatasetKind get kind;

  /// Logical budget only: UTF-8 field bytes plus fixed 64-byte scalar/row
  /// allowance. Not actual wire, memory or SQLite file size.
  int get logicalBytes;

  int measure(List<String?> fields) =>
      64 + utf8.encode(id).length +
      fields.fold<int>(0, (sum, field) =>
          sum + (field == null ? 0 : utf8.encode(field).length));

  @override
  String toString() => 'MasterBundleRow(redacted)';
}

final class MasterOrganizationRow extends MasterBundleRow {
  MasterOrganizationRow({
    required String id,
    required String name,
    required String code,
    required this.active,
  }) : name = MasterBundleLimits.text(name),
       code = MasterBundleLimits.text(code),
       super(id);

  final String name;
  final String code;
  final bool active;

  @override
  MasterDatasetKind get kind => MasterDatasetKind.organizations;
  @override
  int get logicalBytes => measure([name, code]);
}

final class MasterVehicleModelRow extends MasterBundleRow {
  MasterVehicleModelRow({
    required String id,
    required String brand,
    required String model,
    required this.active,
    double? tankCapacityL,
    double? defaultLowPercent,
    double? defaultReserveL,
    DateTime? createdAt,
  }) : brand = MasterBundleLimits.text(brand),
       model = MasterBundleLimits.text(model),
       tankCapacityL = MasterBundleLimits.number(tankCapacityL),
       defaultLowPercent = MasterBundleLimits.number(defaultLowPercent),
       defaultReserveL = MasterBundleLimits.number(defaultReserveL),
       createdAt = MasterBundleLimits.timestamp(createdAt),
       super(id);

  final String brand;
  final String model;
  final bool active;
  final double? tankCapacityL;
  final double? defaultLowPercent;
  final double? defaultReserveL;
  final DateTime? createdAt;

  @override
  MasterDatasetKind get kind => MasterDatasetKind.vehicleModels;
  @override
  int get logicalBytes => measure([brand, model]);
}

final class MasterVehicleTypeRow extends MasterBundleRow {
  MasterVehicleTypeRow({
    required String id,
    required String code,
    required String name,
    required this.active,
    String? marker,
    DateTime? createdAt,
  }) : code = MasterBundleLimits.text(code),
       name = MasterBundleLimits.text(name),
       marker = marker == null ? null :
           MasterBundleLimits.text(marker, optional: true),
       createdAt = MasterBundleLimits.timestamp(createdAt),
       super(id);

  final String code;
  final String name;
  final bool active;
  final String? marker;
  final DateTime? createdAt;

  @override
  MasterDatasetKind get kind => MasterDatasetKind.vehicleTypes;
  @override
  int get logicalBytes => measure([code, name, marker]);
}

final class MasterDataSourceRow extends MasterBundleRow {
  MasterDataSourceRow({
    required String id,
    required String name,
    required String code,
    required String type,
    DateTime? createdAt,
  }) : name = MasterBundleLimits.text(name),
       code = MasterBundleLimits.text(code),
       type = MasterBundleLimits.text(type),
       createdAt = MasterBundleLimits.timestamp(createdAt),
       super(id);

  final String name;
  final String code;
  final String type;
  final DateTime? createdAt;

  @override
  MasterDatasetKind get kind => MasterDatasetKind.dataSources;
  @override
  int get logicalBytes => measure([name, code, type]);
}
