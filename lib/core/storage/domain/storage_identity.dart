import 'store_lifecycle_models.dart';

enum StorageEnvironment { development, staging, production }

String _opaque(String value) {
  // Conservative provisional identifiers, never trim or case-fold IDs.
  final match = RegExp(r'^[A-Za-z0-9._~-]{1,128}$').firstMatch(value);
  if (match == null || match.end != value.length ||
      value == '.' || value == '..') {
    throw ArgumentError('Invalid storage identity.');
  }
  return value;
}

/// Construct from trusted, validated application config and verified account
/// identity only. Construction is not proof of authorization.
final class AccountStoreIdentity {
  AccountStoreIdentity({
    required this.environment,
    required Uri apiBase,
    required String accountId,
  }) : accountId = _opaque(accountId),
       apiBase = _canonicalBase(apiBase);

  final StorageEnvironment environment;
  final Uri apiBase;
  final String accountId;

  static Uri _canonicalBase(Uri uri) {
    if (uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment ||
        uri.path != '/api/' || uri.port < 1 || uri.port > 65535) {
      throw ArgumentError('Invalid storage API identity.');
    }
    return Uri(scheme: 'https', host: uri.host.toLowerCase(),
        port: uri.port == 443 ? null : uri.port, path: '/api/');
  }

  @override
  bool operator ==(Object other) => other is AccountStoreIdentity &&
      other.environment == environment && other.apiBase == apiBase &&
      other.accountId == accountId;

  @override
  int get hashCode => Object.hash(environment, apiBase, accountId);

  @override
  String toString() => 'AccountStoreIdentity(redacted)';
}

/// No implicit all-organizations, null group, wildcard or global scope.
/// The entitlement epoch is opaque and must originate from an admitted
/// authorization snapshot; actual backend mapping remains unverified.
final class WorkspaceIdentity {
  WorkspaceIdentity({
    required this.owner,
    required String organizationId,
    required String groupId,
    required String epoch,
  }) : organizationId = _opaque(organizationId),
       groupId = _opaque(groupId), epoch = _opaque(epoch);

  final AccountStoreIdentity owner;
  final String organizationId;
  final String groupId;
  final String epoch;

  @override
  bool operator ==(Object other) => other is WorkspaceIdentity &&
      other.owner == owner && other.organizationId == organizationId &&
      other.groupId == groupId && other.epoch == epoch;

  @override
  int get hashCode => Object.hash(owner, organizationId, groupId, epoch);

  @override
  String toString() => 'WorkspaceIdentity(redacted)';
}

final class AccountStoreBinding {
  const AccountStoreBinding({required this.owner, required this.storeId});
  final AccountStoreIdentity owner;
  final StoreId storeId;

  @override
  bool operator ==(Object other) => other is AccountStoreBinding &&
      other.owner == owner && other.storeId == storeId;

  @override
  int get hashCode => Object.hash(owner, storeId);

  @override
  String toString() => 'AccountStoreBinding(redacted)';
}

/// Must be read from the actual encrypted store, after key/profile and before
/// migrations or publication. This value is not an attestation by itself.
final class StoreSentinel {
  const StoreSentinel({
    required this.binding,
    required this.formatVersion,
    required this.schemaVersion,
  });

  final AccountStoreBinding binding;
  final int formatVersion;
  final int schemaVersion;

  bool matches(AccountStoreBinding expected, {
    required int formatVersion, required int schemaVersion,
  }) => this.formatVersion > 0 && this.schemaVersion > 0 &&
      binding == expected && this.formatVersion == formatVersion &&
      this.schemaVersion == schemaVersion;
}
