import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import '../../../domain/fuel_calibration.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../l10n/field_labels.dart';
import '../domain/fuel_read_repository.dart';
import 'cubit/fuel_draft_cubit.dart';
import 'fuel_draft_panel.dart';

/// Explicit debug demo route only. No actual account, network or durable store.
final class DemoFuelPage extends StatelessWidget {
  const DemoFuelPage({super.key, required this.snapshot, this.referenceCapacityL});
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
                Text(strings.demoFuelNotice),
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
                    initial: FuelCalibrationDraft(original: snapshot),
                    load: _DemoFuelLoad(snapshot),
                    // The route owns a fabricated, isolated scope. No grant.
                    isScopeCurrent: () => true,
                  );
                },
                child: const FuelDraftPanel(),
              ),
            ),
          ],
        ),
      ),
    );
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
