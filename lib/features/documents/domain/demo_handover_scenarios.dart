import '../../../core/domain/result/result.dart';
import 'demo_handover.dart';
import 'document_models.dart';

/// Observations of a synthetic read, not authorization or a server receipt.
enum DemoHandoverObservation {
  unchangedRevision,
  unavailable,
  differentDocument,
  changedRevision,
  readOnly,
  changedParent,
}

/// Isolated conflict rehearsal. A same-revision read cannot prove whether an
/// ambiguous finalization was applied. The original intent is retained for
/// review; there is deliberately no submit, retry, or success transition.
final class DemoUnknownOutcome {
  const DemoUnknownOutcome(this.intent);
  final DemoFinalizationIntent intent;

  DemoHandoverObservation observe(Result<BastDetail> result) =>
      inspectDemoHandover(intent, result);
}

/// The demo revision is opaque; never compare revision ordering or carry
/// local strokes onto a newly opened snapshot. No I/O or operational policy.
DemoHandoverObservation inspectDemoHandover(
  DemoFinalizationIntent intent,
  Result<BastDetail> result,
) {
  if (result is! Ok<BastDetail>) {
    return DemoHandoverObservation.unavailable;
  }
  final original = intent.reviewed.detail;
  final fresh = result.value;
  final before = original.bast;
  final after = fresh.bast;
  if (!before.id.startsWith('DEMO-BAST-') || after.id != before.id) {
    return DemoHandoverObservation.differentDocument;
  }
  if (after.revision != before.revision) {
    return DemoHandoverObservation.changedRevision;
  }
  if (after.readOnly || after.handedOver) {
    return DemoHandoverObservation.readOnly;
  }
  final parent = original.technicalFap;
  final current = fresh.technicalFap;
  if (parent == null ||
      current == null ||
      !parent.id.startsWith('DEMO-FAP-') ||
      parent.id != current.id ||
      parent.revision != current.revision ||
      parent.unitLabels.length != current.unitLabels.length) {
    return DemoHandoverObservation.changedParent;
  }
  for (var i = 0; i < parent.unitLabels.length; i++) {
    if (parent.unitLabels[i] != current.unitLabels[i]) {
      return DemoHandoverObservation.changedParent;
    }
  }
  return DemoHandoverObservation.unchangedRevision;
}
