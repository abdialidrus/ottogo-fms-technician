import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'data/sqlite_work_repository.dart';
import 'presentation/app.dart';
import 'presentation/work_controller.dart';
import 'presentation/inventory_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const demo = bool.fromEnvironment('FMS_DEMO_MODE');
  if (!demo) {
    runApp(const LockedApp());
    return;
  }
  try {
    final repository = await SqliteWorkRepository.openDemo();
    runApp(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => WorkController(repository)..refresh()),
        ChangeNotifierProvider(create: (_) => InventoryController(repository.inventory)..refresh()),
      ],
      child: const TechnicianApp(),
    ));
  } catch (_) {
    runApp(const LockedApp(message: 'Penyimpanan lokal tidak dapat dibuka. Buka ulang aplikasi.'));
  }
}
