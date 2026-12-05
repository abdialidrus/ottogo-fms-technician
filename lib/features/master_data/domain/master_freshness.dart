import 'master_bundle.dart';

enum MasterFreshness { unknown, stale, freshCandidate }

/// Explicit fixture-only age policy. The oldest observation start governs
/// the whole bundle. No default threshold, server revision or lease proof.
abstract final class MasterFreshnessPolicy {
  static MasterFreshness evaluate(
    MasterBundle bundle, {
    required DateTime? now,
    required Duration? fixtureMaximumAge,
  }) {
    if (now == null || !now.isUtc ||
        fixtureMaximumAge == null || fixtureMaximumAge <= Duration.zero ||
        now.isBefore(bundle.observedThrough)) {
      return MasterFreshness.unknown;
    }
    // DateTime's full supported interval can exceed signed 64-bit duration.
    final age = BigInt.from(now.microsecondsSinceEpoch) -
        BigInt.from(bundle.observedFrom.microsecondsSinceEpoch);
    return age >= BigInt.from(fixtureMaximumAge.inMicroseconds)
        ? MasterFreshness.stale : MasterFreshness.freshCandidate;
  }
}
