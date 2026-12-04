import 'auth.dart';

/// Online-only preview. Never restores a previous token and never opens
/// the offline demo DB. A secure-storage failure cannot authorize a session.
class AuthSession {
  AuthSession(this._gateway, this._vault);
  final AuthGateway _gateway;
  final CredentialVault _vault;
  String? _token;
  AccountProfile? _profile;
  AccountProfile? get profile => _profile;
  bool _busy = false;

  Future<void> initialize() async {
    if (_busy) throw StateError('Session operation active.');
    _busy = true;
    try {
      _token = null;
      _profile = null;
      await _clearVault();
    } finally {
      _busy = false;
    }
  }

  Future<void> _clearVault() async {
    try {
      await _vault.clear();
    } catch (_) {
      throw const AuthFailure(AuthFailureKind.storage);
    }
  }

  Future<AccountProfile> login(String email, String password) async {
    if (_busy || _token != null) throw StateError('Session operation not permitted.');
    _busy = true;
    String? issued;
    try {
      await _clearVault();
      final grant = await _gateway.login(email, password);
      issued = grant.token;
      if (!grant.identity.active) throw const AuthFailure(AuthFailureKind.inactive);
      final result = await _gateway.profile(issued);
      if (result.identity.id != grant.identity.id) throw const AuthFailure(AuthFailureKind.invalidResponse);
      if (!result.identity.active || result.organizationActive == false) {
        throw const AuthFailure(AuthFailureKind.inactive);
      }
      try {
        await _vault.save(issued);
      } catch (_) {
        throw const AuthFailure(AuthFailureKind.storage);
      }
      _token = issued;
      _profile = result;
      return result;
    } catch (_) {
      _token = null;
      _profile = null;
      try { await _clearVault(); } catch (_) { /* Never restore old token. */ }
      if (issued != null) {
        try { await _gateway.logout(issued); } catch (_) { /* Best effort revocation. */ }
      }
      rethrow;
    } finally {
      _busy = false;
    }
  }

  Future<AccountProfile> refresh() async {
    final token = _token;
    final previous = _profile;
    if (_busy || token == null || previous == null) throw StateError('No active session.');
    _busy = true;
    try {
      final next = await _gateway.profile(token);
      if (next.identity.id != previous.identity.id) throw const AuthFailure(AuthFailureKind.invalidResponse);
      if (!next.identity.active || next.organizationActive == false) throw const AuthFailure(AuthFailureKind.inactive);
      _profile = next;
      return next;
    } on AuthFailure catch (e) {
      if ({AuthFailureKind.unauthorized, AuthFailureKind.inactive,
        AuthFailureKind.forbidden, AuthFailureKind.invalidResponse}.contains(e.kind)) {
        _profile = null;
        _token = null;
        await _clearVault();
      }
      rethrow;
    } finally {
      _busy = false;
    }
  }

  /// Local session always closes, even when remote logout fails. No automatic
  /// token restore in this preview. A remote failure is surfaced to the UI.
  Future<void> logout() async {
    if (_busy) throw StateError('Session operation active.');
    _busy = true;
    final token = _token;
    _profile = null;
    _token = null;
    try {
      try {
        if (token != null) await _gateway.logout(token);
      } finally {
        await _clearVault();
      }
    } finally {
      _busy = false;
    }
  }
}
