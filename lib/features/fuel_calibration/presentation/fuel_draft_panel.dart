import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../domain/fuel_calibration.dart';
import '../../../presentation/fuel_calibration_workspace.dart';
import '../domain/fuel_draft_usecases.dart';
import 'cubit/fuel_draft_cubit.dart';

/// Standalone composition. Caller owns BlocProvider, route and session.
/// Deliberately not registered with operational navigation.
final class FuelDraftPanel extends StatelessWidget {
  const FuelDraftPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<FuelDraftCubit>();
    final state = cubit.state;
    if (!state.scopeCurrent) {
      return const Center(child: Text('Akses tidak dapat diverifikasi. Tutup editor.'));
    }
    final review = switch (state.review) {
      null => null,
      FuelDraftReview.scopeMismatch => 'Scope tidak sesuai.',
      FuelDraftReview.changedMaster => 'Master kalibrasi berubah. Perlu review.',
      FuelDraftReview.changedPoints => 'Titik backend berubah. Perlu review.',
      FuelDraftReview.manualReviewRequired => 'Tidak ada perubahan teramati; tetap perlu review.',
    };
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Draft dalam memori — belum tersimpan permanen.'),
          if (state.failure != null)
            const Text('Operasi lokal atau review gagal. Draft asli dipertahankan.'),
          if (review != null) Text(review),
          OutlinedButton(
            onPressed: state.busy ? null : () { unawaited(cubit.review()); },
            child: const Text('Review terhadap data terbaru'),
          ),
        ]),
      ),
      Expanded(child: FuelCalibrationWorkspace(
        draft: state.draft,
        enabled: !state.busy,
        onChanged: (_) {},
        onEditRequested: (point) {
          unawaited(cubit.change(state.draft, UpsertFuelPoint(point)));
        },
        onDiscardRequested: (id) {
          unawaited(cubit.change(state.draft, DiscardFuelEdit(id)));
        },
      )),
    ]);
  }
}
