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
import '../features/documents/domain/demo_installation_review.dart';
import '../features/documents/presentation/documents_page.dart';
import '../features/fuel_calibration/presentation/fuel_browser_page.dart';
import '../features/device_assignment/presentation/demo_vehicle_operations_page.dart';
import '../features/device_assignment/data/demo_vehicle_operations.dart';
import '../features/master_data/data/demo_master_references.dart';
import '../features/master_data/presentation/master_reference_page.dart';
import '../features/vehicles/data/demo_vehicle_browser_source.dart';
import '../features/gps_devices/data/demo_gps_browser_source.dart';
import '../features/gps_devices/presentation/gps_browser_page.dart';
import '../features/vehicles/presentation/vehicle_browser_page.dart';
import '../features/fuel_calibration/data/demo_fuel_browser_source.dart';
import '../domain/vehicle.dart';
import '../l10n/generated/app_localizations.dart';
import '../presentation/adaptive_layout.dart';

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
    // Add missing exact fixture rows only. Never overwrite retained records
    // or infer identity from a matching plate/external ID.
    final catalog = DemoVehicleOperations();
    final references = DemoMasterReferences.catalog(catalog.workspace);
    final gpsSource = DemoGpsBrowserSource(catalog);
    final fuelSource = DemoFuelBrowserSource(catalog);
    final fuelDrafts = repository.demoFuelDrafts;
    final inventory = await repository.inventory.list();
    for (final seed in catalog.inventorySeeds) {
      if (inventory.any((e) => e.id == seed.id ||
          (e.kind == seed.kind && e.normalizedIdentifier == seed.normalizedIdentifier))) {
        continue;
      }
      await repository.inventory.save(seed);
    }
    Widget fuelPage(BuildContext context, Vehicle vehicle) => FuelBrowserPage(
      source: fuelSource, vehicle: vehicle, demoStore: fuelDrafts);
    Widget toolsPage({String? vehicleId}) => DemoVehicleOperationsPage(
      catalog: catalog, initialVehicleId: vehicleId, fuelBuilder: fuelPage);
    final workRepository = LegacyDemoWorkRepository(repository,
      readSnapshot: repository.readDemoSnapshot);
    final documents = FakeDocumentRepository();
    Widget documentsPage({DemoInstallationContext? installation}) => DocumentsPage(
      list: ListBast(documents), detail: GetBastDetail(documents),
      loadPdf: LoadDemoPdf(SyntheticPdfRepository(GetBastDetail(documents))),
      pdfRenderer: const NativeDemoPdfRenderer(), enableDemoHandover: true,
      installation: installation);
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
        child: TechnicianApp(
          masterReferencesBuilder: (_) => MasterReferencePage(catalog: references),
          gpsBrowserBuilder: (_, scan) => GpsBrowserPage(source: gpsSource,
            initialScan: scan, vehicleBuilder: (_, vehicle) => toolsPage(vehicleId: vehicle.id)),
          vehicleBrowserBuilder: (_) => VehicleBrowserPage(source: DemoVehicleBrowserSource(catalog),
            actionsBuilder: (context, vehicle) {
              if (!catalog.vehicles.any((sample) => identical(sample, vehicle))) {
                return const SizedBox.shrink();
              }
              final strings = AppLocalizations.of(context);
              return Column(children: [
                Card(child: ListTile(leading: const Icon(Icons.build_outlined),
                  title: Text(strings.demoVehicleTools), trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => toolsPage(vehicleId: vehicle.id))))),
                Card(child: ListTile(leading: const Icon(Icons.local_gas_station_outlined),
                  title: Text(strings.fuelHeading), trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (context) => fuelPage(context, vehicle))))),
              ]);
            }),
          fuelDemoBuilder: (context) => _DemoFuelSelection(catalog: catalog, builder: fuelPage),
          vehicleToolsBuilder: (_) => toolsPage(),
          vehicleActionsBuilder: (context, entry) {
            final strings = AppLocalizations.of(context);
            final deviceId = catalog.deviceForEntry(entry);
            if (deviceId != null) {
              final matches = catalog.vehicles.where((v) => v.device?.id == deviceId).toList();
              return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(strings.demoGpsSnapshotNotice),
                  if (matches.length == 1 && references.source(matches.single.device?.dataSourceId) != null)
                    ListTile(title: Text(strings.masterDataSources),
                      subtitle: Text(references.source(matches.single.device?.dataSourceId)!.name)),
                  if (matches.length == 1)
                    ListTile(title: Text(strings.demoObservedDevice),
                      subtitle: Text(matches.single.plateNumber ?? matches.single.id),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => toolsPage(vehicleId: matches.single.id))))
                  else Text(strings.demoNoVehicleLink),
                ])));
            }
            final vehicle = catalog.vehicleForEntry(entry);
            if (vehicle == null) return null;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Card(child: Column(children: [
                ListTile(title: Text(strings.workspaceOrganization), subtitle: Text(references.organization.name)),
                if (vehicle.model case final model?) ListTile(title: Text(strings.masterVehicleModels),
                  subtitle: Text('${model.brand} ${model.model}')),
                if (vehicle.type case final type?) ListTile(title: Text(strings.masterVehicleTypes), subtitle: Text(type.name)),
              ])),
              Card(child: ListTile(leading: const Icon(Icons.build_outlined),
                title: Text(strings.demoVehicleTools),
                subtitle: Text(strings.demoVehicleToolsDashboard),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => toolsPage(vehicleId: vehicle.id))))),
              Card(child: ListTile(leading: const Icon(Icons.local_gas_station_outlined),
                title: Text(strings.fuelHeading),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (context) => fuelPage(context, vehicle))))),
            ]);
          },
          documentsBuilder: (_) => documentsPage(),
          installationDocumentsBuilder: (_, installation) =>
            documentsPage(installation: installation),
        ),
      ),
    ));
  } catch (_) {
    runApp(const LockedApp(reason: LockedReason.storageFailed));
  }
}

class _DemoFuelSelection extends StatelessWidget {
  const _DemoFuelSelection({required this.catalog, required this.builder});
  final DemoVehicleOperations catalog;
  final Widget Function(BuildContext, Vehicle) builder;
  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return Scaffold(appBar: AppBar(title: Text(strings.demoPageTitle(strings.fuelHeading))),
      body: SafeArea(child: AdaptiveContent(maxWidth: TechnicianLayout.formMaxWidth,
        child: ListView(padding: const EdgeInsets.all(16), children: [
        Text(strings.demoSelectFuelVehicle),
        for (final vehicle in catalog.vehicles)
          Card(child: ListTile(title: Text(vehicle.plateNumber ?? vehicle.id),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (context) => builder(context, vehicle))))),
      ]))));
  }
}
