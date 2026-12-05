import 'dart:convert';

/// Provisional fixture limits, not server constraints or physical storage size.
abstract final class InventoryCandidateLimits {
  static const maxPages = 200;
  static const maxRecords = 10000;
  static const vehiclePageSize = 20;
  static const gpsPageSize = 10;
  static const maxGroups = 128;
  static const maxTextBytes = 1024;
  static const maxLogicalBytes = 8 * 1024 * 1024;

  static String id(String value) {
    final match = RegExp(r'^[A-Za-z0-9._~-]{1,128}$').firstMatch(value);
    if (match == null || match.end != value.length ||
        value == '.' || value == '..') {
      throw ArgumentError('Invalid inventory fixture identifier.');
    }
    return value;
  }

  static String? optionalId(String? value) => value == null ? null : id(value);

  static String? text(String? value) {
    if (value == null) return null;
    if (value.length > maxTextBytes ||
        value.codeUnits.any((unit) => unit < 32 || (unit >= 127 && unit <= 159))) {
      throw ArgumentError('Invalid inventory fixture text.');
    }
    final bytes = utf8.encode(value);
    if (bytes.length > maxTextBytes || utf8.decode(bytes) != value) {
      throw ArgumentError('Invalid inventory fixture text encoding.');
    }
    return value;
  }

  static double? number(double? value) {
    if (value != null && !value.isFinite) {
      throw ArgumentError('Invalid inventory fixture number.');
    }
    return value;
  }

  static DateTime? timestamp(DateTime? value) {
    if (value != null && !value.isUtc) {
      throw ArgumentError('Inventory fixture timestamp must be UTC.');
    }
    return value;
  }

  static int measure(Iterable<String?> fields, {required int allowance}) =>
      allowance + fields.fold<int>(0, (sum, field) =>
        sum + (field == null ? 0 : utf8.encode(field).length));

  static List<String> groupIds(Iterable<String> values) {
    final seen = <String>{};
    for (final value in values) {
      if (seen.length >= maxGroups || !seen.add(id(value))) {
        throw ArgumentError('Invalid inventory fixture group evidence.');
      }
    }
    if (seen.isEmpty) throw ArgumentError('Explicit group evidence required.');
    return List.unmodifiable(seen);
  }
}
