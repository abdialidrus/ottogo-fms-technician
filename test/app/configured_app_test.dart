import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/app/app.dart';
import 'package:ottogo_fms_technician/app/config/app_config.dart';
import 'package:ottogo_fms_technician/app/config/app_environment.dart';
import 'package:ottogo_fms_technician/app/di/app_dependencies.dart';
import 'package:ottogo_fms_technician/core/network/api_client.dart';
import 'package:ottogo_fms_technician/core/network/api_config.dart';

final class _Probe {}

void main() {
  testWidgets('configured app stays locked and disposes owned dependencies',
      (tester) async {
    var created = 0;
    var disposed = 0;
    final owner = await AppDependencies.initialize(
      config: AppConfig(
        environment: AppEnvironment.staging,
        nativeFlavor: 'staging',
        apiBaseUrl: 'https://staging.example.invalid/api/',
      ),
      register: (container) {
        container.registerLazySingleton<ApiClient>(() {
          created++;
          return ApiClient(config: container.get<ApiConfig>());
        }, dispose: (client) => client.close());
        container.registerSingleton<_Probe>(_Probe(), dispose: (_) {
          disposed++;
        });
      },
    );
    addTearDown(owner.dispose);
    await tester.pumpWidget(ConfiguredApp(dependencies: owner));
    await tester.pumpAndSettle();
    expect(find.textContaining('Akses operasional belum tersedia'), findsOneWidget);
    expect(find.text('Scan perangkat'), findsNothing);
    expect(created, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await owner.dispose();
    expect(disposed, 1);
    expect(created, 0);
    expect(owner.isDisposingOrDisposed, isTrue);
  });
}
