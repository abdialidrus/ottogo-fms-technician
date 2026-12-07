import 'inventory_candidate_generation.dart';
import 'inventory_candidate_limits.dart';

enum InventoryIdentifierKind {
  vehicleId, plateNumber, deviceId, externalId;

  InventoryGenerationKind get inventoryKind => switch (this) {
    vehicleId || plateNumber => InventoryGenerationKind.vehicle,
    deviceId || externalId => InventoryGenerationKind.gps,
  };
}

enum InventoryCaptureStatus { empty, invalid, ambiguous, single }

/// Fabricated literal capture only, not an actual QR protocol.
final class InventoryCapture {
  const InventoryCapture._(this.status, [this.value]);
  final InventoryCaptureStatus status;
  final String? value;
  @override
  String toString() => 'InventoryCapture(redacted)';
}

abstract final class InventoryIdentifierPolicy {
  static const maxCaptures = 16;

  static String? normalize(InventoryIdentifierKind kind, String raw) {
    try {
      InventoryCandidateLimits.text(raw);
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return null;
      // Reject structured/URL-looking captures rather than interpret them
      // as identifiers or routes. This is not a server identifier grammar.
      if (RegExp(r'^[A-Za-z][A-Za-z0-9+.-]*:').hasMatch(trimmed) ||
          trimmed.startsWith('//') || trimmed.startsWith('{') ||
          trimmed.startsWith('[') || trimmed.startsWith('<')) return null;
      final value = switch (kind) {
        InventoryIdentifierKind.vehicleId || InventoryIdentifierKind.deviceId =>
          InventoryCandidateLimits.id(raw),
        InventoryIdentifierKind.plateNumber => trimmed.toUpperCase(),
        InventoryIdentifierKind.externalId => trimmed,
      };
      return InventoryCandidateLimits.text(value);
    } on ArgumentError {
      return null;
    }
  }

  /// Null/empty camera entries are ignored; nonempty invalid input fails
  /// closed even alongside a valid capture. Bound iteration before copying.
  static InventoryCapture capture(InventoryIdentifierKind kind, Iterable<String?> raw) {
    final values = <String>{};
    var count = 0;
    for (final item in raw) {
      if (++count > maxCaptures) return const InventoryCapture._(InventoryCaptureStatus.invalid);
      if (item == null || item.isEmpty) continue;
      final normalized = normalize(kind, item);
      if (normalized == null) return const InventoryCapture._(InventoryCaptureStatus.invalid);
      values.add(normalized);
    }
    if (values.isEmpty) return const InventoryCapture._(InventoryCaptureStatus.empty);
    if (values.length != 1) return const InventoryCapture._(InventoryCaptureStatus.ambiguous);
    return InventoryCapture._(InventoryCaptureStatus.single, values.single);
  }

  static bool matches(InventoryIdentifierKind kind, String? observed, String normalized) {
    if (observed == null || observed.isEmpty) return false;
    // Only plate has a derived lookup key. External IDs stored literally,
    // including leading zero and case; do not normalize stored identity.
    final key = kind == InventoryIdentifierKind.plateNumber
        ? normalize(kind, observed) : observed;
    return key == normalized;
  }
}

enum InventoryFreshness { unknown, stale, freshCandidate }

abstract final class InventoryFreshnessPolicy {
  static InventoryFreshness evaluate(InventoryCandidateGeneration generation,
    {required DateTime now, required Duration? fixtureMaximumAge}) {
    if (!now.isUtc || now.isBefore(generation.observedThrough) ||
        fixtureMaximumAge == null || fixtureMaximumAge <= Duration.zero) {
      return InventoryFreshness.unknown;
    }
    final age = BigInt.from(now.microsecondsSinceEpoch) -
        BigInt.from(generation.observedFrom.microsecondsSinceEpoch);
    return age >= BigInt.from(fixtureMaximumAge.inMicroseconds)
        ? InventoryFreshness.stale : InventoryFreshness.freshCandidate;
  }
}
