import '../../core/storage/domain/storage_identity.dart';
import 'app_config.dart';

/// Composition-boundary mapping only. Caller supplies verified stable account
/// ID, not username, password, token or an inferred identity from connectivity.
AccountStoreIdentity storageIdentityFor(
  AppConfig config, String verifiedAccountId,
) => AccountStoreIdentity(
  environment: StorageEnvironment.values.byName(config.environment.name),
  apiBase: config.api.baseUri,
  accountId: verifiedAccountId,
);
