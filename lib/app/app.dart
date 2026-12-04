import 'dart:async';

import 'package:flutter/material.dart';

import '../presentation/app.dart';
import 'di/app_dependencies.dart';

/// Owns the configured (but still locked) composition. No API resolution,
/// credential restore, DB open or feature navigation during startup.
final class ConfiguredApp extends StatefulWidget {
  const ConfiguredApp({required this.dependencies, super.key});

  final AppDependencies dependencies;

  @override
  State<ConfiguredApp> createState() => _ConfiguredAppState();
}

final class _ConfiguredAppState extends State<ConfiguredApp> {
  late final AppDependencies _dependencies = widget.dependencies;

  @override
  void initState() {
    super.initState();
    // Capture ownership even if this widget is removed before its first build.
    final dependencies = _dependencies;
    if (dependencies.isDisposingOrDisposed) {
      throw StateError('Cannot mount closed application dependencies.');
    }
  }

  @override
  void didUpdateWidget(covariant ConfiguredApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.dependencies, _dependencies)) {
      throw StateError('Replace the composition owner instead of its dependencies.');
    }
  }

  @override
  void dispose() {
    unawaited(
      _dependencies.dispose().then<void>(
        (_) {},
        onError: (Object error, StackTrace stackTrace) {
          // Do not report raw errors, payloads or configuration.
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: StateError('Application resource cleanup failed.'),
              library: 'FMS Technician',
            ),
          );
        },
      ),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const LockedApp(
    message: 'Akses operasional belum tersedia. Integrasi sesi dan penyimpanan aman belum diaktifkan.',
  );
}
