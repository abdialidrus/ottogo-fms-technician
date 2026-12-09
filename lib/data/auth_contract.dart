import '../domain/auth.dart';

/// Contract examples supplied from Dev (Full) Swagger, 2026-12-04.
/// Strict required fields for authorization; no guessed envelope fallback.
Map<String, dynamic> _object(Object? value) {
  if (value is! Map<String, dynamic>) throw const AuthFailure(AuthFailureKind.invalidResponse);
  return value;
}
String _text(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) throw const AuthFailure(AuthFailureKind.invalidResponse);
  return value;
}
String? _optionalText(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) throw const AuthFailure(AuthFailureKind.invalidResponse);
  return value;
}
bool _flag(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! bool) throw const AuthFailure(AuthFailureKind.invalidResponse);
  return value;
}
List<dynamic> _list(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! List) throw const AuthFailure(AuthFailureKind.invalidResponse);
  return value;
}

AccountIdentity _identity(Map<String, dynamic> json) {
  final org = json['organization'] == null ? null : _object(json['organization']);
  return AccountIdentity(id: _text(json, 'id'), email: _text(json, 'email'),
    fullName: _text(json, 'fullName'), userType: _text(json, 'userType'),
    active: _flag(json, 'active'), isFirstLogin: _flag(json, 'isFirstLogin'),
    orgRole: _optionalText(json, 'orgRole'),
    organizationId: _optionalText(json, 'organizationId') ??
      (org == null ? null : _optionalText(org, 'id')));
}

LoginGrant parseLogin(Object? body) {
  final json = _object(body);
  return LoginGrant(token: _text(json, 'token'), identity: _identity(_object(json['user'])));
}

AccountProfile parseProfile(Object? body) {
  final json = _object(_object(body)['data']);
  final org = json['organization'] == null ? null : _object(json['organization']);
  final features = _list(json, 'features').map((v) {
    if (v is! String) throw const AuthFailure(AuthFailureKind.invalidResponse);
    return v;
  });
  final modules = _list(json, 'modules').map((v) {
    final m = _object(v);
    return ModuleAccess(key: _text(m, 'key'), active: _flag(m, 'active'),
      granted: _flag(m, 'granted'), packageKey: _optionalText(m, 'packageKey'),
      action: _optionalText(m, 'action'));
  });
  final groups = _list(json, 'groups').map((v) {
    final g = _object(v);
    return AccountGroup(id: _text(g, 'id'), organizationId: _text(g, 'organizationId'),
      name: _text(g, 'name'), code: _text(g, 'code'), active: _flag(g, 'active'));
  });
  return AccountProfile(identity: _identity(json), features: features, modules: modules,
    groups: groups, organizationName: org == null ? null : _optionalText(org, 'name'),
    organizationLogo: _optionalText(json, 'organizationLogo'),
    reportedOrganizationId: _optionalText(json, 'organizationId'),
    nestedOrganizationId: org == null ? null : _optionalText(org, 'id'),
    organizationActive: org == null ? null : _flag(org, 'active'));
}

void parseLogout(Object? body) {
  _text(_object(body), 'message');
}
