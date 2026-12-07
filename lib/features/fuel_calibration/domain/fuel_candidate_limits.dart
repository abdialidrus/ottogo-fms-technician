import 'dart:convert';

/// Fabricated candidate limits, not backend or native resource guarantees.
abstract final class FuelCandidateLimits {
  static const maxTextBytes = 1024;
  static const maxGroups = 128;
  static const maxPoints = 10000;
  static const maxLiveEdits = 10000;
  static const maxUsedIds = 10000;
  static const maxRevisions = 256;
  static const maxSnapshotBytes = 8 * 1024 * 1024;
  static const maxRevisionBytes = 8 * 1024 * 1024;
  static const maxHistoryBytes = 32 * 1024 * 1024;

  static String id(String value) {
    final match = RegExp(r'^[A-Za-z0-9._~-]{1,128}$').firstMatch(value);
    if (match == null || match.end != value.length ||
        value == '.' || value == '..') {
      throw ArgumentError('Invalid fuel fixture identifier.');
    }
    return value;
  }

  static String? text(String? value) {
    if (value == null) return null;
    if (value.length > maxTextBytes ||
        value.codeUnits.any((unit) => unit < 32 || (unit >= 127 && unit <= 159))) {
      throw ArgumentError('Invalid fuel fixture text.');
    }
    final bytes = utf8.encode(value);
    if (bytes.length > maxTextBytes || utf8.decode(bytes) != value) {
      throw ArgumentError('Invalid fuel fixture encoding.');
    }
    return value;
  }

  static double binary64(num value) {
    final converted = value.toDouble();
    if (!converted.isFinite ||
        (value is int && BigInt.from(converted) != BigInt.from(value))) {
      throw ArgumentError('Invalid fuel fixture binary64 value.');
    }
    return converted;
  }

  static DateTime utc(DateTime value) {
    if (!value.isUtc) throw ArgumentError('Fuel fixture UTC timestamp required.');
    return value;
  }

  static int measure(Iterable<String?> values, {required int allowance}) =>
      allowance + values.fold<int>(0, (sum, value) =>
        sum + (value == null ? 0 : utf8.encode(value).length));
}

/// Keep integer mV distinct from binary64 mV, including integer values
/// outside the exactly representable double range. No decimal-wire claim.
final class FuelCandidateMeasurement {
  FuelCandidateMeasurement({required num mv, required num liters})
    : mv = _mv(mv), liters = FuelCandidateLimits.binary64(liters);

  static num _mv(num value) {
    if (!value.isFinite) throw ArgumentError('Invalid fuel fixture mV.');
    return value;
  }

  final num mv;
  final double liters;
  bool get integerMv => mv is int;

  /// Semantic numeric equality within the mV tag, not sign-bit equality
  /// for zero. No tolerance, rounding, interpolation or normalization.
  bool sameAs(FuelCandidateMeasurement other) =>
      integerMv == other.integerMv && mv == other.mv && liters == other.liters;

  @override
  String toString() => 'FuelCandidateMeasurement(redacted)';
}
