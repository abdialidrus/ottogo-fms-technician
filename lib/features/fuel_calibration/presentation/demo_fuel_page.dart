import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import '../../../domain/fuel_calibration.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../l10n/field_labels.dart';
import '../domain/demo_fuel_draft_store.dart';
import '../domain/fuel_read_repository.dart';
import 'cubit/fuel_draft_cubit.dart';
import 'fuel_draft_panel.dart';

/// Explicit debug demo route only. Optional isolated synthetic persistence.
final class DemoFuelPage extends StatelessWidget {
  const DemoFuelPage({super.key, required this.snapshot, this.referenceCapacityL,
    this.load, this.isScopeCurrent, this.initialDraft, this.demoStore})
    : assert((initialDraft == null) == (demoStore == null));
  final FuelCalibrationDraft? initialDraft;
  final DemoFuelDraftStore? demoStore;
  final UseCase<FuelCalibrationSnapshot, FuelSelection>? load;
  final bool Function()? isScopeCurrent;
  final double? referenceCapacityL;
  final FuelCalibrationSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(strings.demoPageTitle(strings.fuelHeading))),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(snapshot.calibration.vehicle.plateNumber ?? snapshot.calibration.vehicleId,
                  style: Theme.of(context).textTheme.titleMedium),
                Text(demoStore == null ? strings.demoFuelNotice : strings.demoFuelSavedNotice),
                if (referenceCapacityL case final capacity?) ...[
                  Text('${strings.masterReferenceCapacity}: ${measurementLabel(capacity, Localizations.localeOf(context).languageCode)} L'),
                  Text(strings.masterCapacityNotice),
                ],
              ]),
            ),
            Expanded(
              child: BlocProvider(
                create: (_) {
                  return FuelDraftCubit(
                    initial: initialDraft ?? FuelCalibrationDraft(original: snapshot),
                    demoStore: demoStore,
                    load: load ?? _DemoFuelLoad(snapshot),
                    // The route owns a fabricated, isolated scope. No grant.
                    isScopeCurrent: isScopeCurrent ?? () => true,
                  );
                },
                child: _DraftExitGuard(durableDemo: demoStore != null),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Route-owned edits are temporary. Confirm before abandoning them.
class _DraftExitGuard extends StatefulWidget {
  const _DraftExitGuard({required this.durableDemo});
  final bool durableDemo;
  @override
  State<_DraftExitGuard> createState() => _DraftExitGuardState();
}

class _DraftExitGuardState extends State<_DraftExitGuard> {
  bool _allow = false, _confirming = false;
  Future<void> _leave() async {
    if (_confirming || !mounted) return;
    final cubit = context.read<FuelDraftCubit>();
    if (cubit.state.busy) return;
    final strings = AppLocalizations.of(context);
    _confirming = true;
    try {
      final accepted = await showDialog<bool>(context: context, builder: (context) =>
        AlertDialog(title: Text(strings.fuelExitDraft),
          content: Text(strings.fuelExitDraftNotice),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(strings.cancel)),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(strings.fuelExitDraft)),
          ]));
      if (!mounted || accepted != true) return;
      setState(() => _allow = true);
      Navigator.of(context).pop();
    } finally { _confirming = false; }
  }
  @override
  Widget build(BuildContext context) {
    final state = context.watch<FuelDraftCubit>().state;
    return PopScope<void>(canPop: _allow || !state.busy &&
      (widget.durableDemo || state.draft.edits.isEmpty),
      onPopInvokedWithResult: (didPop, _) { if (!didPop) _leave(); },
      child: const FuelDraftPanel());
  }
}

/// Review against the same static fixture, not a fresh server observation.
final class _DemoFuelLoad
    implements UseCase<FuelCalibrationSnapshot, FuelSelection> {
  const _DemoFuelLoad(this.snapshot);
  final FuelCalibrationSnapshot snapshot;

  @override
  Future<Result<FuelCalibrationSnapshot>> call(FuelSelection params) async {
    if (params.vehicleId != snapshot.calibration.vehicleId ||
        params.calibrationId != snapshot.calibration.id) {
      return const Result.error(AuthorizationFailure());
    }
    return Result.ok(snapshot);
  }
}
