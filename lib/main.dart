import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'data/dio_auth_gateway.dart';
import 'data/secure_credential_vault.dart';
import 'domain/auth_session.dart';
import 'presentation/auth_preview.dart';
import 'data/sqlite_work_repository.dart';
import 'domain/inventory.dart';
import 'presentation/app.dart';
import 'presentation/work_controller.dart';
import 'features/inventory/data/repositories/legacy_demo_inventory_reader.dart';
import 'features/inventory/domain/usecases/load_demo_inventory.dart';
import 'features/inventory/presentation/cubit/inventory_cubit.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // OS-level preference; modern large-screen/windowing policies may override it.
  // Never prevent app launch when the platform cannot honor the preference.
  try {
    await SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
  } on PlatformException {
    // Layout remains constraint-driven.
  } on MissingPluginException {
    // Development platform may not implement orientation control.
  }
  const demo = bool.fromEnvironment('FMS_DEMO_MODE');
  const authPreview = bool.fromEnvironment('FMS_AUTH_PREVIEW');
  if (demo && authPreview) {
    runApp(const LockedApp(message: 'Pilih satu mode development.'));
    return;
  }
  if (authPreview) {
    const origin = String.fromEnvironment('FMS_API_ORIGIN');
    try {
      final dio = createAuthClient(origin);
      runApp(AuthPreviewApp(session: AuthSession(DioAuthGateway(dio),
        SecureCredentialVault(const FlutterSecureStorage()))));
    } catch (_) {
      runApp(const LockedApp(message: 'Konfigurasi HTTPS API belum valid.'));
    }
    return;
  }
  if (!demo) {
    runApp(const LockedApp(message: 'Akses operasional belum tersedia. Pilih mode development secara eksplisit.'));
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
    runApp(ChangeNotifierProvider(
      create: (_) => WorkController(repository)..refresh(),
      child: BlocProvider(
        create: (_) {
          final cubit = InventoryCubit(
            LoadDemoInventory(LegacyDemoInventoryReader(repository.inventory)),
          );
          unawaited(cubit.refresh());
          return cubit;
        },
        child: const TechnicianApp(),
      ),
    ));
  } catch (_) {
    runApp(const LockedApp(message: 'Penyimpanan lokal tidak dapat dibuka. Buka ulang aplikasi.'));
  }
}
