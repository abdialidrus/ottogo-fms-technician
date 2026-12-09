import 'package:bloc/bloc.dart';

import '../../../../core/domain/failure/failure.dart';
import '../../../../core/domain/result/result.dart';
import '../../domain/demo_handover.dart';
import '../../domain/demo_installation_review.dart';
import '../../domain/document_models.dart';

final class DemoHandoverState {
  const DemoHandoverState(this.draft, {this.failure, this.intent});
  final DemoHandoverDraft draft;
  final Failure? failure;
  final DemoFinalizationIntent? intent;
}

final class DemoHandoverCubit extends Cubit<DemoHandoverState> {
  DemoHandoverCubit(BastDetail detail, {DemoInstallationReview? installationReview}) :
    super(DemoHandoverState(DemoHandoverDraft.start(detail, installationReview: installationReview)));

  void _apply(Result<DemoHandoverDraft> result) {
    if (isClosed || state.intent != null) return;
    switch (result) {
      case Ok<DemoHandoverDraft>(:final value):
        emit(DemoHandoverState(value));
      case Err<DemoHandoverDraft>(:final failure):
        emit(DemoHandoverState(state.draft, failure: failure));
    }
  }

  void fill(BastVehicle row, TechnicalField field) =>
    _apply(state.draft.fill(row, field));

  void capture(DemoHandoverDraft reviewed, SignerSlot slot, DemoStrokeSample sample) {
    if (isClosed || state.intent != null || !identical(reviewed, state.draft)) return;
    _apply(state.draft.capture(slot, sample));
  }

  void clearCapture(SignerSlot slot) => _apply(state.draft.clearCapture(slot));

  void acknowledge({required bool installation, required bool handover, required bool note}) =>
    _apply(state.draft.acknowledge(installation: installation, handover: handover, note: note));

  bool accept(DemoFinalizationIntent intent) {
    if (isClosed || state.intent != null || !identical(intent.reviewed, state.draft) ||
        state.draft.blockers.isNotEmpty) return false;
    emit(DemoHandoverState(state.draft, intent: intent));
    return true;
  }
}
