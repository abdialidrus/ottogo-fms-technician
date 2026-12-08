import 'work_candidate_evidence.dart';
import 'work_candidate_identity.dart';

/// Closed fabricated catalog; these are not backend identifiers or permissions.
enum WorkFixtureSelection {
  vehicleA, vehicleB, gpsA, gpsB, attach, detach, replacement,
  odometerSync, hourmeter, odometer, fuelDraft, bast,
}

sealed class WorkCaptureItem {
  WorkCaptureItem(String evidenceId) : evidenceId = WorkCandidateLimits.id(evidenceId);
  final String evidenceId;
  @override
  String toString() => 'WorkCaptureItem(redacted)';
}

final class CaptureManualWorkEvidence extends WorkCaptureItem {
  CaptureManualWorkEvidence({required String evidenceId, required this.namespace,
    required String literal})
    : literal = WorkCandidateLimits.text(literal), super(evidenceId) {
    if (literal.trim().isEmpty) throw ArgumentError('Empty manual capture.');
  }
  final WorkManualNamespace namespace;
  final String literal;
}

final class CapturePinnedWorkEvidence extends WorkCaptureItem {
  CapturePinnedWorkEvidence({required String evidenceId, required this.selection})
    : super(evidenceId);
  final WorkFixtureSelection selection;
}

/// Exact draft revision expectation. No caller-supplied observed evidence,
/// timestamp, generation, coverage, measurement or source authority.
final class CaptureCandidateWorkEvidence {
  CaptureCandidateWorkEvidence({required this.expected, required this.next,
    required Iterable<WorkCaptureItem> items}) : items = _bounded(items) {
    if (expected.work != next.work || expected == next) {
      throw ArgumentError('Invalid work capture revision.');
    }
  }
  final CandidateWorkRevisionId expected, next;
  final List<WorkCaptureItem> items;

  static List<WorkCaptureItem> _bounded(Iterable<WorkCaptureItem> items) {
    final ids = <String>{};
    final rows = <WorkCaptureItem>[];
    for (final item in items) {
      if (rows.length >= WorkCandidateLimits.maxEvidence ||
          !ids.add(item.evidenceId)) {
        throw ArgumentError('Invalid work capture count or identity.');
      }
      rows.add(item);
    }
    if (rows.isEmpty) throw ArgumentError('Empty work capture.');
    return List.unmodifiable(rows);
  }

  @override
  String toString() => 'CaptureCandidateWorkEvidence(redacted)';
}
