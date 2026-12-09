import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import '../../../domain/fuel_calibration.dart';
import '../../../domain/master_data.dart';
import '../../../domain/vehicle_download.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/fuel_read_repository.dart';
import 'cubit/fuel_draft_cubit.dart';
import 'fuel_draft_panel.dart';

/// Explicit debug demo route only. No actual account, network or durable store.
final class DemoFuelPage extends StatelessWidget {
  const DemoFuelPage({super.key});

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
              child: Text(strings.demoFuelNotice),
            ),
            Expanded(
              child: BlocProvider(
                create: (_) {
                  final snapshot = _snapshot();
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

FuelCalibrationSnapshot _snapshot() {
  final at = DateTime.utc(2026, 12, 4);
  const calibrationId = 'demo-fuel-calibration';
  final points = [
    for (final (index, mv, liters) in [
      (1, 500, 0.0),
      (2, 1250, 50.0),
      (3, 2000, 100.0),
      (4, 2750, 150.0),
      (5, 3500, 200.0),
    ])
      FuelCalibrationPoint(
        id: 'demo-point-$index',
        calibrationId: calibrationId,
        mv: mv,
        liters: liters,
        active: true,
        createdAt: at,
      ),
  ];
  return FuelCalibrationSnapshot(
    workspace: VehicleWorkspace(
      account: MasterScope(
        origin: 'https://fuel-preview.example.invalid',
        accountId: 'demo-fuel-account',
        scopeKey: 'demo-fuel-scope',
      ),
      organizationId: 'demo-org',
    ),
    calibration: FuelCalibration(
      id: calibrationId,
      vehicleId: 'demo-fuel-vehicle',
      vehicle: const CalibrationVehicleSummary(
        id: 'demo-fuel-vehicle',
        organizationId: 'demo-org',
        plateNumber: 'DEMO-UNIT-001',
        name: 'DEMO',
        active: true,
      ),
      tankCapacityL: 200,
      active: true,
      createdAt: at,
      points: points,
    ),
    points: points,
    fetchedAt: at,
  );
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
