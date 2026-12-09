import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import 'document_models.dart';
import 'demo_installation_review.dart';

/// Quantized normalized demo strokes. No identity, PNG, wall-clock or official
/// signature evidence. A real capture contract requires encrypted persistence.
typedef DemoPoint = (int, int);
typedef DemoFieldKey = (String, TechnicalField);

final class DemoStrokeSample {
  DemoStrokeSample(Iterable<Iterable<DemoPoint>> strokes)
      : strokes = List.unmodifiable(strokes.map(List<DemoPoint>.unmodifiable));
  final List<List<DemoPoint>> strokes;

  bool get valid {
    if (strokes.isEmpty || strokes.length > 32) return false;
    var count = 0;
    var movement = false;
    for (final stroke in strokes) {
      if (stroke.isEmpty) return false;
      count += stroke.length;
      if (count > 2048) return false;
      for (final (x, y) in stroke) {
        if (x < 0 || x > 1000 || y < 0 || y > 1000) return false;
      }
      if (stroke.length >= 2) {
        final first = stroke.first;
        movement |= stroke.any((p) =>
          (p.$1 - first.$1).abs() + (p.$2 - first.$2).abs() >= 10);
      }
    }
    return movement;
  }
}

final class DemoCapture {
  const DemoCapture._(this.slotId, this.documentId, this.revision,
    this.contentGeneration, this.sample);
  final String slotId;
  final String documentId;
  final String revision;
  final int contentGeneration;
  final DemoStrokeSample sample;
}

enum DemoHandoverBlock {
  readOnly, missingParent, missingSignature, missingInstallation,
  missingHandover, missingTechnicalField,
}

/// No server write, transport envelope, official FINAL or signature authority.
/// Each transition creates a new immutable review identity.
final class DemoHandoverDraft {
  DemoHandoverDraft.start(BastDetail detail, {DemoInstallationReview? installationReview})
    : this._(detail, installationReview: installationReview);
  DemoHandoverDraft._(this.detail, {
    this.installationReview,
    Map<DemoFieldKey, String> fills = const {},
    Map<String, DemoCapture> captures = const {},
    this.generation = 0, this.installation = false,
    this.handover = false, this.note = false,
  }) : fills = Map.unmodifiable(fills), captures = Map.unmodifiable(captures) {
    if (installationReview != null && !identical(installationReview!.detail, detail)) {
      throw ArgumentError('Mismatched demo installation document review.');
    }
  }

  final BastDetail detail;
  final DemoInstallationReview? installationReview;
  final Map<DemoFieldKey, String> fills;
  final Map<String, DemoCapture> captures;
  final int generation;
  final bool installation;
  final bool handover;
  /// Fixed synthetic note toggle; no free-form real client details.
  final bool note;

  BastSnapshot get bast => detail.bast;
  bool get editable => !bast.readOnly && !bast.handedOver &&
    bast.id.startsWith('DEMO-BAST-') && detail.technicalFap != null;
  bool get hasRecordedSignature =>
    bast.signers.any((s) => s.observation == SignerObservation.recorded);

  /// Meter is intentionally not editable until type/units are confirmed.
  /// Editing material content with an existing recorded signature is blocked
  /// until a verified re-sign policy exists.
  bool mayFill(BastVehicle row, TechnicalField field) => editable &&
    !hasRecordedSignature && field != TechnicalField.meter &&
    bast.vehicles.any((v) => identical(v, row)) &&
    row.values[field] == null && row.fillCandidates.contains(field);

  Result<DemoHandoverDraft> fill(BastVehicle row, TechnicalField field) {
    if (!mayFill(row, field)) return const Result.error(InvalidOperationFailure());
    final key = (row.id, field);
    if (fills.containsKey(key)) return Result.ok(this);
    return Result.ok(DemoHandoverDraft._(detail,
      installationReview: installationReview, fills: {...fills, key: 'DEMO-FILL-${field.name.toUpperCase()}'},
      generation: generation + 1));
  }

  bool mayCapture(SignerSlot slot) => editable &&
    bast.signers.any((s) => identical(s, slot)) &&
    slot.observation == SignerObservation.missing &&
    !captures.containsKey(slot.id);

  Result<DemoHandoverDraft> capture(SignerSlot slot, DemoStrokeSample sample) {
    if (!mayCapture(slot) || !sample.valid) {
      return const Result.error(InvalidOperationFailure());
    }
    return Result.ok(DemoHandoverDraft._(detail, installationReview: installationReview, fills: fills,
      captures: {...captures, slot.id: DemoCapture._(
        slot.id, bast.id, bast.revision, generation, sample)},
      generation: generation, installation: installation,
      handover: handover, note: note));
  }

  Result<DemoHandoverDraft> clearCapture(SignerSlot slot) {
    if (!editable || !bast.signers.any((s) => identical(s, slot)) ||
        !captures.containsKey(slot.id)) {
      return const Result.error(InvalidOperationFailure());
    }
    final remaining = {...captures}..remove(slot.id);
    return Result.ok(DemoHandoverDraft._(detail, installationReview: installationReview, fills: fills,
      captures: remaining, generation: generation, installation: installation,
      handover: false, note: note));
  }

  Result<DemoHandoverDraft> acknowledge({
    required bool installation, required bool handover, required bool note,
  }) {
    if (!editable || (handover && !installation)) {
      return const Result.error(InvalidOperationFailure());
    }
    return Result.ok(DemoHandoverDraft._(detail, installationReview: installationReview, fills: fills, captures: captures,
      generation: generation, installation: installation, handover: handover,
      note: note));
  }

  bool signed(SignerSlot slot) {
    if (!bast.signers.any((s) => identical(s, slot))) return false;
    if (slot.observation == SignerObservation.recorded) return true;
    final capture = captures[slot.id];
    return capture != null && capture.documentId == bast.id &&
      capture.revision == bast.revision && capture.contentGeneration == generation;
  }

  List<DemoHandoverBlock> get blockers => List.unmodifiable([
    if (bast.readOnly || bast.handedOver || !bast.id.startsWith('DEMO-BAST-'))
      DemoHandoverBlock.readOnly,
    if (detail.technicalFap == null) DemoHandoverBlock.missingParent,
    if (bast.vehicles.any((row) => TechnicalField.values.any((field) =>
      mayFill(row, field) && !fills.containsKey((row.id, field)))))
      DemoHandoverBlock.missingTechnicalField,
    if (bast.signers.any((s) => s.requiredForReview && !signed(s)))
      DemoHandoverBlock.missingSignature,
    if (!installation) DemoHandoverBlock.missingInstallation,
    if (!handover) DemoHandoverBlock.missingHandover,
  ]);
}

/// Monotonic clock is supplied by the UI owner. Never infer elapsed time from
/// periodic tick count or wall-clock. A permit is bound to exact draft identity.
final class DemoReviewGate {
  DemoReviewGate(this._elapsed);
  final Duration Function() _elapsed;
  DemoHandoverDraft? _reviewed;
  Duration? _start;
  static const minimum = Duration(seconds: 10);

  bool begin(DemoHandoverDraft draft) {
    invalidate();
    if (draft.blockers.isNotEmpty) return false;
    _reviewed = draft;
    _start = _elapsed();
    return true;
  }

  void invalidate() {
    _reviewed = null;
    _start = null;
  }

  Duration remaining(DemoHandoverDraft draft) {
    final start = _start;
    if (start == null || !identical(draft, _reviewed)) return minimum;
    final passed = _elapsed() - start;
    if (passed.isNegative) {
      invalidate();
      return minimum;
    }
    return passed >= minimum ? Duration.zero : minimum - passed;
  }

  Result<DemoFinalizationIntent> confirm(DemoHandoverDraft draft) {
    if (!identical(draft, _reviewed) || draft.blockers.isNotEmpty ||
        remaining(draft) != Duration.zero) {
      return const Result.error(InvalidOperationFailure());
    }
    invalidate();
    return Result.ok(DemoFinalizationIntent._(draft));
  }
}

/// In-memory simulation only. No serialization, dispatch, server status change.
final class DemoFinalizationIntent {
  const DemoFinalizationIntent._(this.reviewed);
  final DemoHandoverDraft reviewed;
}
