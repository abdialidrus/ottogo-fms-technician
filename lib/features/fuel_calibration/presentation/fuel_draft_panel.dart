import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/domain/result/result.dart';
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
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
        content: Text('Perubahan tidak diterapkan. Periksa draft terbaru.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<FuelDraftCubit>();
    final state = cubit.state;
    if (!state.scopeCurrent) {
      return const Center(child: Padding(
        padding: EdgeInsets.all(16),
        child: Text('Akses tidak dapat diverifikasi. Tutup editor.'),
      ));
    }
    final review = switch (state.review) {
      null => null,
      FuelDraftReview.scopeMismatch => 'Scope tidak sesuai.',
      FuelDraftReview.changedMaster => 'Master kalibrasi berubah. Perlu review.',
      FuelDraftReview.changedPoints => 'Titik backend berubah. Perlu review.',
      FuelDraftReview.manualReviewRequired => 'Tidak ada perubahan teramati; tetap perlu review.',
    };
    return FuelCalibrationWorkspace(
      draft: state.draft,
      enabled: !state.busy,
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
        if (state.failure != null)
          const Text('Operasi lokal atau review gagal. Draft asli dipertahankan.'),
        if (review != null) Text(review),
        OutlinedButton(
          onPressed: state.busy ? null : () { unawaited(cubit.review()); },
          child: const Text('Review terhadap data terbaru'),
        ),
      ]),
    );
  }
}
