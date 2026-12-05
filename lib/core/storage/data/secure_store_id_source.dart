import 'dart:math';

import '../domain/account_binding.dart';
import '../domain/store_lifecycle_models.dart';

/// Random opaque ID, not derived from account, host or token. Collision
/// handling belongs to the atomic persistent reservation; no blind retry.
final class SecureStoreIdSource implements StoreIdSource {
  const SecureStoreIdSource();

  @override
  StoreId generate() {
    final random = Random.secure();
    return StoreId(List.generate(
      16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join());
  }
}
