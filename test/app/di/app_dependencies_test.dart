import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:ottogo_fms_technician/app/config/app_config.dart';
import 'package:ottogo_fms_technician/app/config/app_environment.dart';
import 'package:ottogo_fms_technician/app/di/app_dependencies.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/network/api_client.dart';
import 'package:ottogo_fms_technician/core/network/api_config.dart';

AppConfig config(AppEnvironment environment) => AppConfig(
  environment: environment,
  nativeFlavor: environment.name,
  apiBaseUrl: 'https://${environment.name}.example.invalid/api/',
);

final class _Probe {
  const _Probe();
}

void registerNetwork(GetIt container, {void Function()? onCreate,
  void Function()? onDispose}) {
  container.registerLazySingleton<ApiClient>(
    () {
      onCreate?.call();
      return ApiClient(config: container.get<ApiConfig>());
    },
    dispose: (client) {
      client.close();
      onDispose?.call();
    },
  );
}

void main() {
  test('runtime config is registered first; containers are isolated', () async {
    final development = config(AppEnvironment.development);
    final staging = config(AppEnvironment.staging);
    final a = await AppDependencies.initialize(config: development, register: (container) {
      expect(container.get<AppConfig>(), same(development));
      expect(container.get<ApiConfig>(), same(development.api));
      registerNetwork(container);
    });
    addTearDown(a.dispose);
    final b = await AppDependencies.initialize(config: staging, register: registerNetwork);
    addTearDown(b.dispose);
    expect(a.config, same(development));
    expect(b.config, same(staging));
    expect(a.apiClient, same(a.apiClient));
    expect(a.apiClient, isNot(same(b.apiClient)));
    await a.dispose();
    expect(() => a.apiClient, throwsStateError);
    expect(b.config, same(staging));
  });

  test('disposing an unused lazy resource never creates it', () async {
    var created = 0;
    var disposed = 0;
    final owner = await AppDependencies.initialize(
      config: config(AppEnvironment.development),
      register: (container) => registerNetwork(container,
        onCreate: () => created++, onDispose: () => disposed++),
    );
    addTearDown(owner.dispose);
    await owner.dispose();
    expect(created, 0);
    expect(disposed, 0);
  });

  test('concurrent disposal shares completion and blocks new resolution', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    var disposed = 0;
    final owner = await AppDependencies.initialize(
      config: config(AppEnvironment.development),
      register: (container) {
        registerNetwork(container, onDispose: () => disposed++);
        container.registerSingleton<_Probe>(const _Probe(), dispose: (_) async {
          entered.complete();
          await release.future;
        });
      },
    );
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      await owner.dispose();
    });
    final client = owner.apiClient;
    final first = owner.dispose();
    final second = owner.dispose();
    expect(second, same(first));
    expect(owner.isDisposingOrDisposed, isTrue);
    expect(() => owner.config, throwsStateError);
    expect(() => owner.apiClient, throwsStateError);
    await entered.future.timeout(const Duration(seconds: 5));
    release.complete();
    await first;
    expect(disposed, 1);
    final result = await client.request<int>(
      method: ApiMethod.get, path: 'vehicles', decode: (_) => 1,
    );
    expect((result as Err<int>).failure, const InvalidOperationFailure());
    expect(owner.dispose(), same(first));
  });

  test('initialization failure cleans resources and preserves primary error', () async {
    final primary = StateError('synthetic init failure');
    var disposed = 0;
    await expectLater(
      AppDependencies.initialize(config: config(AppEnvironment.development), register: (container) {
        container.registerSingleton<_Probe>(const _Probe(), dispose: (_) { disposed++; });
        throw primary;
      }),
      throwsA(same(primary)),
    );
    expect(disposed, 1);
  });

  test('missing network registration is a startup failure', () async {
    var disposed = 0;
    await expectLater(
      AppDependencies.initialize(config: config(AppEnvironment.development), register: (container) {
        container.registerSingleton<_Probe>(const _Probe(), dispose: (_) { disposed++; });
      }),
      throwsStateError,
    );
    expect(disposed, 1);
  });

  test('double failure retains both causes and safe diagnostic string', () async {
    final primary = StateError('synthetic private startup');
    final cleanup = StateError('synthetic private cleanup');
    await expectLater(
      AppDependencies.initialize(config: config(AppEnvironment.development), register: (container) {
        container.registerSingleton<_Probe>(const _Probe(), dispose: (_) => throw cleanup);
        throw primary;
      }),
      throwsA(isA<DependencyInitializationFailure>()
        .having((value) => value.initializationError, 'primary', same(primary))
        .having((value) => value.cleanupError, 'cleanup', same(cleanup))
        .having((value) => value.initializationStack.toString().isNotEmpty, 'primary stack', isTrue)
        .having((value) => value.cleanupStack.toString().isNotEmpty, 'cleanup stack', isTrue)
        .having((value) => value.toString(), 'safe diagnostic', 'DependencyInitializationFailure')),
    );
  });

  test('disposal failure is observable, terminal and never retried implicitly', () async {
    final cleanup = StateError('synthetic disposal failure');
    var attempts = 0;
    final owner = await AppDependencies.initialize(
      config: config(AppEnvironment.development),
      register: (container) {
        registerNetwork(container);
        container.registerSingleton<_Probe>(const _Probe(), dispose: (_) {
          attempts++;
          throw cleanup;
        });
      },
    );
    final first = owner.dispose();
    await expectLater(first, throwsA(same(cleanup)));
    expect(owner.dispose(), same(first));
    await expectLater(owner.dispose(), throwsA(same(cleanup)));
    expect(attempts, 1);
    expect(() => owner.apiClient, throwsStateError);
  });
}
