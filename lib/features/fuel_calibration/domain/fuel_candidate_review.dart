import 'fuel_candidate_draft.dart';
import 'fuel_candidate_snapshot.dart';

enum FuelObservationFreshness { unknown, stale, freshCandidate }

abstract final class FuelObservationFreshnessPolicy {
  static FuelObservationFreshness evaluate(FuelSnapshotManifest manifest,
    {required DateTime now, required Duration? maximumAge}) {
    if (!now.isUtc || now.isBefore(manifest.observedThrough) ||
        maximumAge == null || maximumAge <= Duration.zero) {
      return FuelObservationFreshness.unknown;
    }
    final age = BigInt.from(now.microsecondsSinceEpoch) -
        BigInt.from(manifest.observedFrom.microsecondsSinceEpoch);
    return age >= BigInt.from(maximumAge.inMicroseconds)
        ? FuelObservationFreshness.stale : FuelObservationFreshness.freshCandidate;
  }
}

enum FuelMasterDifference { vehicleActive, calibrationActive, tankCapacity, createdAt, groupMembership }
enum FuelPointDifference { added, removed, changed }
enum FuelReviewVerdict { manualReviewRequired, conflictingObservation }

final class FuelObservedPointDifference {
  const FuelObservedPointDifference._(this.pointId, this.kind);
  final String pointId;
  final FuelPointDifference kind;
  @override
  String toString() => 'FuelObservedPointDifference(redacted)';
}

/// Advisory observation only. No server revision, execution eligibility,
/// rebase or authorization inferred even when every observed field matches.
final class FuelDraftReviewEvidence {
  FuelDraftReviewEvidence._({
    required this.revision, required this.original, required this.latest,
    required this.originalFreshness,
    required List<FuelMasterDifference> masterDifferences,
    required List<FuelObservedPointDifference> pointDifferences,
  }) : masterDifferences = List.unmodifiable(masterDifferences),
       pointDifferences = List.unmodifiable(pointDifferences);

  final FuelRevisionIdentity revision;
  final FuelSnapshotManifest original, latest;
  final FuelObservationFreshness originalFreshness;
  /// Same-generation comparison is only a self-observation, not a new fetch.
  bool get distinctGeneration => original.identity != latest.identity;
  final List<FuelMasterDifference> masterDifferences;
  final List<FuelObservedPointDifference> pointDifferences;
  FuelReviewVerdict get verdict =>
      masterDifferences.isEmpty && pointDifferences.isEmpty
        ? FuelReviewVerdict.manualReviewRequired : FuelReviewVerdict.conflictingObservation;

  /// Pure classification over fabricated domain values; the storage owner
  /// independently controls current admission, freshness and pinned inputs.
  static FuelDraftReviewEvidence compare(FuelDraftHistory history,
    FuelCandidateSnapshot latest, {required FuelObservationFreshness originalFreshness}) {
    final original = history.original;
    if (history.identity.target != latest.identity.target) {
      throw ArgumentError('Fuel fixture review target mismatch.');
    }
    final oldGroups = original.vehicle.groupIds.toSet();
    final newGroups = latest.vehicle.groupIds.toSet();
    final masterDifferences = <FuelMasterDifference>[
      if (original.vehicle.active != latest.vehicle.active) FuelMasterDifference.vehicleActive,
      if (original.master.active != latest.master.active) FuelMasterDifference.calibrationActive,
      if (original.master.tankCapacityL != latest.master.tankCapacityL) FuelMasterDifference.tankCapacity,
      if (original.master.createdAt != latest.master.createdAt) FuelMasterDifference.createdAt,
      if (oldGroups.length != newGroups.length || !oldGroups.containsAll(newGroups))
        FuelMasterDifference.groupMembership,
    ];
    final ids = {...original.points.keys, ...latest.points.keys}.toList()..sort();
    final pointDifferences = <FuelObservedPointDifference>[];
    for (final id in ids) {
      final before = original.points[id], after = latest.points[id];
      final kind = before == null ? FuelPointDifference.added
        : after == null ? FuelPointDifference.removed
        : !before.sameAs(after) ? FuelPointDifference.changed : null;
      if (kind != null) pointDifferences.add(FuelObservedPointDifference._(id, kind));
    }
    return FuelDraftReviewEvidence._(revision: history.current.identity,
      original: original.manifest, latest: latest.manifest,
      originalFreshness: originalFreshness, masterDifferences: masterDifferences,
      pointDifferences: pointDifferences);
  }

  @override
  String toString() => 'FuelDraftReviewEvidence(redacted)';
}
