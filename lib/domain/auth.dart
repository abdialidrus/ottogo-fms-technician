enum AuthFailureKind { invalidCredentials, inactive, forbidden, rateLimited, unauthorized, network, server, invalidResponse, storage, unexpected }

class AuthFailure implements Exception {
  const AuthFailure(this.kind, {this.retryAfterSeconds});
  final AuthFailureKind kind;
  final int? retryAfterSeconds;
}

class AccountIdentity {
  const AccountIdentity({required this.id, required this.email, required this.fullName,
    required this.userType, required this.active, required this.isFirstLogin,
    this.orgRole, this.organizationId});
  final String id, email, fullName, userType;
  final String? orgRole, organizationId;
  final bool active, isFirstLogin;
}

class ModuleAccess {
  const ModuleAccess({required this.key, required this.active, required this.granted,
    this.packageKey, this.action});
  final String key;
  final bool active, granted;
  final String? packageKey, action;
}

class AccountGroup {
  const AccountGroup({required this.id, required this.organizationId,
    required this.name, required this.code, required this.active});
  final String id, organizationId, name, code;
  final bool active;
}

class AccountProfile {
  AccountProfile({required this.identity, required Iterable<String> features,
    required Iterable<ModuleAccess> modules, required Iterable<AccountGroup> groups,
    this.organizationName, this.organizationLogo, this.organizationActive,
    this.reportedOrganizationId, this.nestedOrganizationId})
    : features = Set.unmodifiable(features), modules = List.unmodifiable(modules),
      groups = List.unmodifiable(groups);

  final AccountIdentity identity;
  final Set<String> features;
  final List<ModuleAccess> modules;
  final List<AccountGroup> groups;
  final String? organizationName, organizationLogo;
  /// Preserve both auth/me values without collapsing disagreement or absence.
  /// The legacy identity.organizationId fallback is display compatibility only.
  final String? reportedOrganizationId, nestedOrganizationId;
  final bool? organizationActive;

  /// UI capability only; never a substitute for server-side authorization.
  /// Ambiguous duplicate keys fail closed until their semantics are confirmed.
  bool allows(String key) {
    if (!identity.active || organizationActive == false || key.trim().isEmpty) return false;
    final matches = modules.where((m) => m.key == key).toList();
    return matches.length == 1 && matches.single.active && matches.single.granted;
  }
}

class LoginGrant {
  const LoginGrant({required this.token, required this.identity});
  final String token;
  final AccountIdentity identity;
}

abstract interface class AuthGateway {
  Future<LoginGrant> login(String email, String password);
  Future<AccountProfile> profile(String token);
  Future<void> logout(String token);
}

abstract interface class CredentialVault {
  Future<void> save(String token);
  Future<void> clear();
}
