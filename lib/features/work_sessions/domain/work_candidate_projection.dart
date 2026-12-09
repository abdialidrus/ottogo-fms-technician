import 'work_candidate_evidence.dart';
import 'work_candidate_history.dart';
import 'work_candidate_identity.dart';
import 'work_candidate_payload.dart';
import 'work_candidate_read_tokens.dart';

enum CandidateWorkProjectionStatus { current, stale, denied, busy, requiresReview }

/// Page order: recordedAt descending, then ASCII work identity ascending.
/// Limits are fixture-only, not a production API contract.
final class CandidateWorkListRequest {
  CandidateWorkListRequest({this.limit = 20, this.kind, this.state, this.cursor}) {
    if (limit < 1 || limit > maxPageSize) {
      throw ArgumentError('Invalid work fixture page size.');
    }
  }
  static const maxPageSize = 32;
  final int limit;
  final CandidateWorkKind? kind;
  final CandidateWorkState? state;
  final CandidateWorkPageCursor? cursor;
}

/// Minimal list row: no notes, raw evidence, or mutation authority.
final class CandidateWorkSummary {
  const CandidateWorkSummary({
    required this.identity, required this.revision, required this.ordinal,
    required this.kind, required this.state, required this.recordedAt,
    required this.evidenceCount,
  });

  factory CandidateWorkSummary.fromRevision(CandidateWorkRevision r) =>
      CandidateWorkSummary(identity: r.identity.work, revision: r.identity,
        ordinal: r.ordinal, kind: r.payload.kind, state: r.state,
        recordedAt: r.recordedAt, evidenceCount: r.evidence.length);

  final CandidateWorkId identity;
  final CandidateWorkRevisionId revision;
  final int ordinal, evidenceCount;
  final CandidateWorkKind kind;
  final CandidateWorkState state;
  final DateTime recordedAt;
  @override
  String toString() => 'CandidateWorkSummary(redacted)';
}

final class CandidateWorkPage {
  CandidateWorkPage({required this.token, required Iterable<CandidateWorkSummary> items,
    required this.nextCursor}) : items = List.unmodifiable(
      items.take(CandidateWorkListRequest.maxPageSize + 1)) {
    if (this.items.length > CandidateWorkListRequest.maxPageSize) {
      throw ArgumentError('Invalid work fixture page.');
    }
  }
  final CandidateWorkProjectionToken token;
  final List<CandidateWorkSummary> items;
  final CandidateWorkPageCursor? nextCursor;
  @override
  String toString() => 'CandidateWorkPage(redacted)';
}

enum WorkEvidenceProvenance { manualLiteral, pinnedFixtureObservation }

/// Original evidence only, with introduction revision. Even fixtureObserved
/// never proves operational identity, freshness, permission or assignment.
final class CandidateWorkEvidenceReview {
  const CandidateWorkEvidenceReview({required this.evidence, required this.introducedIn});
  final WorkEvidence evidence;
  final CandidateWorkRevisionId introducedIn;
  WorkEvidenceProvenance get provenance => evidence is ManualWorkEvidence
      ? WorkEvidenceProvenance.manualLiteral : WorkEvidenceProvenance.pinnedFixtureObservation;
  WorkEvidenceCoverage get coverage => switch (evidence) {
    ManualWorkEvidence m => m.coverage,
    PinnedWorkEvidence p => p.coverage,
  };
  bool get operationallyVerified => false;
  @override
  String toString() => 'CandidateWorkEvidenceReview(redacted)';
}

/// Immutable selected revision, not the full retained history. No authority
/// for historical snapshots; a current receipt is still checked by the owner.
/// Returned data cannot be retroactively erased; recheck token before display.
final class CandidateWorkDetail {
  CandidateWorkDetail({required this.token, required this.revision,
    required this.currentRevision, required this.currentReceipt,
    required Iterable<CandidateWorkEvidenceReview> evidence})
    : evidence = List.unmodifiable(evidence.take(WorkCandidateLimits.maxEvidence + 1)) {
    if (this.evidence.length > WorkCandidateLimits.maxEvidence ||
        revision.identity.work != currentRevision.work ||
        (currentReceipt != null &&
          (revision.identity != currentRevision || currentReceipt!.revision != currentRevision))) {
      throw ArgumentError('Invalid work detail projection.');
    }
  }
  final CandidateWorkProjectionToken token;
  final CandidateWorkRevision revision;
  final CandidateWorkRevisionId currentRevision;
  final CandidateWorkReceipt? currentReceipt;
  final List<CandidateWorkEvidenceReview> evidence;
  bool get isHistorical => revision.identity != currentRevision;
  @override
  String toString() => 'CandidateWorkDetail(redacted)';
}

/// The absence result is scoped to the same generation as present detail.
/// Callers must not publish either after its token becomes stale or denied.
final class CandidateWorkDetailRead {
  CandidateWorkDetailRead({required this.token, required this.detail}) {
    if (detail != null && !identical(detail!.token, token)) {
      throw ArgumentError('Invalid work detail token.');
    }
  }
  final CandidateWorkProjectionToken token;
  final CandidateWorkDetail? detail;
  @override
  String toString() => 'CandidateWorkDetailRead(redacted)';
}
