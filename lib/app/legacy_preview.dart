import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../core/network/api_client.dart';
import '../features/authentication/data/guarded_auth_gateway.dart';
import '../data/secure_credential_vault.dart';
import '../domain/auth_session.dart';
import '../features/authentication/data/legacy_auth_repository.dart';
import '../features/authentication/presentation/bloc/auth_bloc.dart';
import '../presentation/auth_preview.dart';
import '../data/sqlite_work_repository.dart';
import '../domain/inventory.dart';
import '../presentation/app.dart';
import '../l10n/locked_reason.dart';
import '../features/work_sessions/data/legacy_demo_work_repository.dart';
import '../features/work_sessions/domain/demo_work_usecases.dart';
import '../features/work_sessions/presentation/bloc/demo_work_bloc.dart';
import '../features/inventory/data/repositories/legacy_demo_inventory_reader.dart';
import '../features/inventory/domain/usecases/load_demo_inventory.dart';
import '../features/inventory/presentation/cubit/inventory_cubit.dart';

import '../features/documents/data/fake_document_repository.dart';
import '../features/documents/data/synthetic_pdf_repository.dart';
import '../features/documents/data/native_demo_pdf_renderer.dart';
import '../features/documents/domain/demo_pdf.dart';
import '../features/documents/domain/document_usecases.dart';
import '../features/documents/presentation/documents_page.dart';
import '../features/fuel_calibration/presentation/demo_fuel_page.dart';
import '../features/device_assignment/presentation/demo_vehicle_operations_page.dart';

import 'config/bootstrap_policy.dart';

/// Explicit, unflavored debug-only migration preview. No production route.
Future<void> launchLegacyPreview(LegacyLaunchMode mode) async {
  if (mode == LegacyLaunchMode.authPreview) {
    const origin = String.fromEnvironment('FMS_API_ORIGIN');
    try {
      final config = authPreviewApiConfig(origin);
      runApp(AuthPreviewApp(createBloc: () {
        final transport = ApiClient(config: config);
        final repository = LegacyAuthRepository(
          AuthSession(GuardedAuthGateway(transport),
            SecureCredentialVault(const FlutterSecureStorage())),
          closeTransport: transport.close,
        );
        return AuthBloc(repository: repository);
      }));
    } catch (_) {
      runApp(const LockedApp(reason: LockedReason.invalidOrigin));
    }
    return;
  }
  if (mode != LegacyLaunchMode.demo) {
    runApp(const LockedApp(reason: LockedReason.explicitDevelopment));
    return;
  }
  try {
    final repository = await SqliteWorkRepository.openDemo();
    // Synthetic seed only, never overwrite existing demo records.
    if (!(await repository.inventory.list()).any((e) => e.kind == InventoryKind.vehicle)) {
      await repository.inventory.save(InventoryEntry(id: 'synthetic-vehicle-baseline-v1',
        kind: InventoryKind.vehicle, identifier: 'DEMO-UNIT-001', site: 'DEMO SITE',
        label: 'Kendaraan contoh', updatedAt: DateTime.utc(2026, 12, 4)));
    }
    if (!(await repository.inventory.list()).any((e) => e.kind == InventoryKind.device)) {
      await repository.inventory.save(InventoryEntry(id: 'synthetic-device-baseline-v1',
        kind: InventoryKind.device, identifier: 'DEMO-GPS-001', site: 'DEMO SITE',
        label: 'GPS contoh', updatedAt: DateTime.utc(2026, 12, 4)));
    }
    final workRepository = LegacyDemoWorkRepository(repository);
    final documents = FakeDocumentRepository();
    runApp(BlocProvider(
      create: (_) {
        final bloc = DemoWorkBloc(
          load: LoadDemoWork(workRepository),
          save: SaveDemoWork(workRepository),
        );
        unawaited(bloc.refresh());
        return bloc;
      },
      child: BlocProvider(
        create: (_) {
          final cubit = InventoryCubit(
            LoadDemoInventory(LegacyDemoInventoryReader(repository.inventory)),
          );
          unawaited(cubit.refresh());
          return cubit;
        },
        child: TechnicianApp(fuelDemoBuilder: (_) => const DemoFuelPage(),
          vehicleToolsBuilder: (_) => const DemoVehicleOperationsPage(),
          documentsBuilder: (_) => DocumentsPage(
          list: ListBast(documents), detail: GetBastDetail(documents),
          loadPdf: LoadDemoPdf(SyntheticPdfRepository(GetBastDetail(documents))),
          pdfRenderer: const NativeDemoPdfRenderer(),
          enableDemoHandover: true,
        )),
      ),
    ));
  } catch (_) {
    runApp(const LockedApp(reason: LockedReason.storageFailed));
  }
}
