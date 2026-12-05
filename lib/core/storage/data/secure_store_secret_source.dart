import 'dart:math';

import '../domain/store_lifecycle_models.dart';
import '../domain/store_lifecycle_ports.dart';

/// Uses the platform secure RNG. If unavailable, throws; the lifecycle
/// blocks rather than using a deterministic or non-secure fallback.
final class SecureStoreSecretSource implements StoreSecretSource {
  const SecureStoreSecretSource();

  @override
  StoreSecret generate() {
    final random = Random.secure();
    return StoreSecret(List.generate(
      32, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join());
  }
}
