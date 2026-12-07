import 'fuel_candidate_limits.dart';
import 'fuel_candidate_snapshot.dart';

final class FuelDraftIdentity {
  FuelDraftIdentity({required this.target, required String draftId})
      : draftId = FuelCandidateLimits.id(draftId);
  final FuelCandidateTarget target;
  final String draftId;
  @override
  bool operator ==(Object other) => other is FuelDraftIdentity &&
      other.target == target && other.draftId == draftId;
  @override
  int get hashCode => Object.hash(target, draftId);
  @override
  String toString() => 'FuelDraftIdentity(redacted)';
}

final class FuelRevisionIdentity {
  FuelRevisionIdentity({required this.draft, required String revisionId})
      : revisionId = FuelCandidateLimits.id(revisionId);
  final FuelDraftIdentity draft;
  final String revisionId;
  @override
  bool operator ==(Object other) => other is FuelRevisionIdentity &&
      other.draft == draft && other.revisionId == revisionId;
  @override
  int get hashCode => Object.hash(draft, revisionId);
  @override
  String toString() => 'FuelRevisionIdentity(redacted)';
}

/// Separate local namespace; never interpreted as a backend point ID.
final class FuelLocalEditId {
  FuelLocalEditId(String value) : value = FuelCandidateLimits.id(value);
  final String value;
  @override
  bool operator ==(Object other) => other is FuelLocalEditId && other.value == value;
  @override
  int get hashCode => value.hashCode;
  @override
  String toString() => 'FuelLocalEditId(redacted)';
}

enum FuelLocalEditKind { append, correction }

final class FuelLocalEdit {
  FuelLocalEdit.append({required this.id, required this.measurement})
    : targetPointId = null;
  FuelLocalEdit.correction({required this.id, required this.measurement,
    required String targetPointId})
    : targetPointId = FuelCandidateLimits.id(targetPointId);
  final FuelLocalEditId id;
  final FuelCandidateMeasurement measurement;
  final String? targetPointId;
  FuelLocalEditKind get kind => targetPointId == null
      ? FuelLocalEditKind.append : FuelLocalEditKind.correction;
  int get logicalBytes => FuelCandidateLimits.measure(
    [id.value, targetPointId], allowance: 64);
  @override
  String toString() => 'FuelLocalEdit(redacted)';
}

final class FuelUsedEditId {
  const FuelUsedEditId._(this.id, this.targetPointId, {required this.retired});
  final FuelLocalEditId id;
  final String? targetPointId;
  final bool retired;
  int get logicalBytes => FuelCandidateLimits.measure(
    [id.value, targetPointId], allowance: 32);
  @override
  String toString() => 'FuelUsedEditId(redacted)';
}

sealed class FuelLocalChange {
  const FuelLocalChange();
}
final class FuelUpsertEdit extends FuelLocalChange {
  const FuelUpsertEdit(this.edit);
  final FuelLocalEdit edit;
}
final class FuelDiscardEdit extends FuelLocalChange {
  const FuelDiscardEdit(this.id);
  final FuelLocalEditId id;
}

/// One exact transition. No arbitrary replacement of a working copy.
final class FuelRevisionStep {
  FuelRevisionStep({required this.expected, required this.next, required this.change}) {
    if (expected.draft != next.draft || expected == next) {
      throw ArgumentError('Invalid fuel revision transition.');
    }
  }
  final FuelRevisionIdentity expected, next;
  final FuelLocalChange change;
  @override
  String toString() => 'FuelRevisionStep(redacted)';
}

/// Computed immutable state, never caller-assembled revision/ledger maps.
final class FuelDraftRevision {
  FuelDraftRevision._({required this.identity, required this.originalIdentity,
    required this.step, required Map<FuelLocalEditId, FuelLocalEdit> edits,
    required Map<FuelLocalEditId, FuelUsedEditId> usedIds, required this.logicalBytes})
      : edits = Map.unmodifiable(edits), usedIds = Map.unmodifiable(usedIds);

  final FuelRevisionIdentity identity;
  final FuelSnapshotIdentity originalIdentity;
  final FuelRevisionStep? step;
  FuelRevisionIdentity? get predecessor => step?.expected;
  final Map<FuelLocalEditId, FuelLocalEdit> edits;
  final Map<FuelLocalEditId, FuelUsedEditId> usedIds;
  final int logicalBytes;
  @override
  String toString() => 'FuelDraftRevision(redacted)';
}

/// Pure deterministic transition/replay model. This does not read/write a DB,
/// mint authority, establish commit acknowledgement or recover process death.
final class FuelDraftHistory {
  factory FuelDraftHistory.start({
    required FuelDraftIdentity identity,
    required FuelCandidateSnapshot original,
    required FuelRevisionIdentity initial,
  }) {
    if (identity.target != original.identity.target || initial.draft != identity ||
        !original.master.active || !original.vehicle.active) {
      throw ArgumentError('Invalid fuel draft original or identity.');
    }
    final bytes = FuelCandidateLimits.measure([initial.revisionId], allowance: 128);
    final revision = FuelDraftRevision._(identity: initial,
      originalIdentity: original.identity, step: null, edits: const {},
      usedIds: const {}, logicalBytes: bytes);
    return FuelDraftHistory._(identity, original, List.unmodifiable([revision]), bytes);
  }

  /// Rehearse recovery from ordered persisted intent records. F must compare
  /// reconstructed states/ledger and pointers with independently read rows.
  factory FuelDraftHistory.replay({
    required FuelDraftIdentity identity,
    required FuelCandidateSnapshot original,
    required FuelRevisionIdentity initial,
    required Iterable<FuelRevisionStep> steps,
  }) {
    var history = FuelDraftHistory.start(identity: identity, original: original, initial: initial);
    for (final step in steps) {
      history = history.apply(step);
    }
    return history;
  }

  const FuelDraftHistory._(this.identity, this.original, this.revisions, this.logicalBytes);
  final FuelDraftIdentity identity;
  final FuelCandidateSnapshot original;
  final List<FuelDraftRevision> revisions;
  final int logicalBytes;
  FuelDraftRevision get current => revisions.last;

  FuelDraftHistory apply(FuelRevisionStep step) {
    if (step.expected != current.identity ||
        step.next.draft != identity ||
        revisions.any((r) => r.identity == step.next) ||
        revisions.length >= FuelCandidateLimits.maxRevisions) {
      throw ArgumentError('Stale, reused or exhausted fuel revision.');
    }
    final edits = Map<FuelLocalEditId, FuelLocalEdit>.of(current.edits);
    final used = Map<FuelLocalEditId, FuelUsedEditId>.of(current.usedIds);
    switch (step.change) {
      case FuelUpsertEdit(:final edit):
        final prior = used[edit.id];
        if (prior != null &&
            (prior.retired || prior.targetPointId != edit.targetPointId)) {
          throw ArgumentError('Retired or retargeted fuel edit identity.');
        }
        final target = edit.targetPointId;
        if (target != null &&
            (original.points[target]?.active != true ||
              edits.values.any((e) => e.id != edit.id && e.targetPointId == target))) {
          throw ArgumentError('Invalid or duplicate fuel correction target.');
        }
        if (prior == null && used.length >= FuelCandidateLimits.maxUsedIds ||
            !edits.containsKey(edit.id) && edits.length >= FuelCandidateLimits.maxLiveEdits) {
          throw ArgumentError('Fuel edit budget exhausted.');
        }
        edits[edit.id] = edit;
        used[edit.id] = FuelUsedEditId._(edit.id, target, retired: false);
      case FuelDiscardEdit(:final id):
        final prior = used[id];
        if (prior == null || prior.retired || !edits.containsKey(id)) {
          throw ArgumentError('Missing live fuel edit.');
        }
        edits.remove(id);
        used[id] = FuelUsedEditId._(id, prior.targetPointId, retired: true);
    }
    var bytes = FuelCandidateLimits.measure(
      [step.next.revisionId, step.expected.revisionId], allowance: 256);
    for (final edit in edits.values) {
      bytes += edit.logicalBytes;
      if (bytes > FuelCandidateLimits.maxRevisionBytes) {
        throw ArgumentError('Fuel fixture revision budget exceeded.');
      }
    }
    for (final entry in used.values) {
      bytes += entry.logicalBytes;
      if (bytes > FuelCandidateLimits.maxRevisionBytes) {
        throw ArgumentError('Fuel fixture ledger budget exceeded.');
      }
    }
    if (logicalBytes + bytes > FuelCandidateLimits.maxHistoryBytes) {
      throw ArgumentError('Fuel fixture history budget exceeded.');
    }
    final revision = FuelDraftRevision._(identity: step.next,
      originalIdentity: original.identity, step: step,
      edits: edits, usedIds: used, logicalBytes: bytes);
    return FuelDraftHistory._(identity, original,
      List.unmodifiable([...revisions, revision]), logicalBytes + bytes);
  }

  @override
  String toString() => 'FuelDraftHistory(redacted)';
}
