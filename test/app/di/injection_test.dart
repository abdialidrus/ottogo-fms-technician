import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/app/config/app_config.dart';
import 'package:ottogo_fms_technician/app/config/app_environment.dart';
import 'package:ottogo_fms_technician/app/di/injection.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/network/api_client.dart';

void main() {
  // Requires genuine generated injection.config.dart from build_runner.
  test('generated registration creates separate owned network singletons', () async {
    final a = await createAppDependencies(AppConfig(
      environment: AppEnvironment.development, nativeFlavor: 'development',
      apiBaseUrl: 'https://dev.example.invalid/api/',
    ));
    addTearDown(a.dispose);
    final b = await createAppDependencies(AppConfig(
      environment: AppEnvironment.staging, nativeFlavor: 'staging',
      apiBaseUrl: 'https://staging.example.invalid/api/',
    ));
    addTearDown(b.dispose);
    final client = a.apiClient;
    expect(client, same(a.apiClient));
    expect(client, isNot(same(b.apiClient)));
    await a.dispose();
    final result = await client.request<int>(
      method: ApiMethod.get, path: 'vehicles', decode: (_) => 1,
    );
    expect((result as Err<int>).failure, const InvalidOperationFailure());
    expect(b.config.environment, AppEnvironment.staging);
  });
}
