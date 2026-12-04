import 'dart:async';

import 'package:get_it/get_it.dart';

import '../../core/network/api_client.dart';
import '../../core/network/api_config.dart';
import '../config/app_config.dart';

/// Composition-root-only registration seam. Feature classes receive their
/// dependencies through constructors; they must never receive this callback
/// or a service locator.
typedef RegisterDependencies = FutureOr<void> Function(GetIt container);

/// Retains both failures for the trusted diagnostic boundary, without
/// including raw exceptions or stack traces in its string representation.
final class DependencyInitializationFailure implements Exception {
  const DependencyInitializationFailure({
    required this.initializationError,
    required this.initializationStack,
    required this.cleanupError,
    required this.cleanupStack,
  });

  final Object initializationError;
  final StackTrace initializationStack;
  final Object cleanupError;
  final StackTrace cleanupStack;

  @override
  String toString() => 'DependencyInitializationFailure';
}

/// Owns an isolated application container. No global locator, no session
/// restoration, no automatic network calls. Only bootstrap/composition code
/// may use this object, and it must not retain or expose the container.
final class AppDependencies {
  AppDependencies._(this._container);

  final GetIt _container;
  Future<void>? _disposeFuture;

  /// Register validated runtime inputs before generated registrations.
  /// The callback must finish all registrations before returning; it must
  /// not retain the container or publish resources outside this owner.
  static Future<AppDependencies> initialize({
    required AppConfig config,
    required RegisterDependencies register,
  }) async {
    final container = GetIt.asNewInstance();
    try {
      container
        ..registerSingleton<AppConfig>(config)
        ..registerSingleton<ApiConfig>(config.api);
      await register(container);
      if (!container.isRegistered<ApiClient>()) {
        throw StateError('Required network dependency is not registered.');
      }
      return AppDependencies._(container);
    } on Object catch (initializationError, initializationStack) {
      try {
        await container.reset();
      } on Object catch (cleanupError, cleanupStack) {
        Error.throwWithStackTrace(
          DependencyInitializationFailure(
            initializationError: initializationError,
            initializationStack: initializationStack,
            cleanupError: cleanupError,
            cleanupStack: cleanupStack,
          ),
          initializationStack,
        );
      }
      rethrow;
    }
  }

  bool get isDisposingOrDisposed => _disposeFuture != null;

  void _ensureActive() {
    if (isDisposingOrDisposed) {
      throw StateError('Application dependencies are closed.');
    }
  }

  AppConfig get config {
    _ensureActive();
    return _container.get<AppConfig>();
  }

  /// First access creates the lazy singleton; callers must not close it.
  ApiClient get apiClient {
    _ensureActive();
    return _container.get<ApiClient>();
  }

  /// Blocks resolution synchronously, then awaits cleanup. All callers
  /// receive the same completion, including failure. No lazy resolution
  /// solely for cleanup. Owners must stop consumers before disposal.
  Future<void> dispose() {
    final previous = _disposeFuture;
    if (previous != null) {
      return previous;
    }
    final completion = Completer<void>();
    _disposeFuture = completion.future;
    unawaited(_reset(completion));
    return completion.future;
  }

  Future<void> _reset(Completer<void> completion) async {
    try {
      await _container.reset();
      completion.complete();
    } on Object catch (error, stackTrace) {
      completion.completeError(error, stackTrace);
    }
  }
}
