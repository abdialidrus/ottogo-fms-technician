import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/domain/result/result.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../l10n/app_formats.dart';
import '../../../core/design_system/components/app_message.dart';
import '../../../core/design_system/theme/app_semantic_colors.dart';
import '../../../domain/fuel_calibration.dart';
import '../../../presentation/fuel_calibration_workspace.dart';
import '../domain/fuel_draft_usecases.dart';
import 'cubit/fuel_draft_cubit.dart';

/// Standalone composition. Caller owns BlocProvider, route and session.
/// Deliberately not registered with operational navigation.
final class FuelDraftPanel extends StatelessWidget {
  const FuelDraftPanel({super.key});

  Future<void> _change(BuildContext context, FuelDraftCubit cubit,
      FuelCalibrationDraft expected, FuelDraftChange change) async {
    final result = await cubit.change(expected, change);
    if (!context.mounted || cubit.isClosed) return;
    if (result is Err<void>) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text(AppLocalizations.of(context).fuelEditRejected),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final cubit = context.watch<FuelDraftCubit>();
    final state = cubit.state;
    if (!state.scopeCurrent) {
      return Center(child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(strings.fuelAccessDenied),
      ));
    }
    final review = switch (state.review) {
      null => null,
      FuelDraftReview.scopeMismatch => strings.fuelScopeMismatch,
      FuelDraftReview.changedMaster => strings.fuelMasterChanged,
      FuelDraftReview.changedPoints => strings.fuelPointsChanged,
      FuelDraftReview.manualReviewRequired => strings.fuelManualReview,
    };
    return FuelCalibrationWorkspace(
      draft: state.draft,
      enabled: !state.busy && !state.persistenceBlocked,
      // Intent callbacks take precedence over the legacy controlled callback.
      onChanged: (_) {},
      onEditRequested: (point) {
        unawaited(_change(context, cubit, state.draft, UpsertFuelPoint(point)));
      },
      onDiscardRequested: (id) {
        unawaited(_change(context, cubit, state.draft, DiscardFuelEdit(id)));
      },
      header: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 12),
        Text('${strings.masterRecordId}: ${state.draft.original.calibration.id}'),
        Text(strings.updatedUtc(AppFormats.dateTime(state.draft.original.fetchedAt.toUtc(), Localizations.localeOf(context)))),
        Text(strings.fuelPointCoverageNotice),
        if (state.persistenceBlocked)
          AppMessage(message: strings.demoFuelDraftSaveBlocked, tone: AppTone.warning, icon: Icons.warning_amber)
        else if (state.failure != null)
          AppMessage(message: strings.fuelReviewFailed, tone: AppTone.warning, icon: Icons.warning_amber),
        if (review != null) Text(review),
        OutlinedButton(
          onPressed: state.busy || state.persistenceBlocked ? null : () { unawaited(cubit.review()); },
          child: Text(strings.fuelReview),
        ),
      ]),
    );
  }
}
