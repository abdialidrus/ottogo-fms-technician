import '../../domain/failure/failure.dart';
import '../../domain/result/result.dart';
import '../../storage/domain/storage_identity.dart';
import '../domain/profile_entitlement_facts.dart';

/// Isolated candidate projection from the documented auth/me data envelope.
/// No endpoint invocation or change to the legacy preview parser. Unknown
/// fields (including PII and features) are not copied into these facts.
/// Source provenance and freshness must be established by a future adapter.
final class ProfileEntitlementDecoder {
  const ProfileEntitlementDecoder();

  Result<ProfileEntitlementFacts> decode(
    Object? body,
    AccountStoreIdentity expected,
  ) {
    try {
      final data = _object(_object(body)['data']);
      if (_text(data['id']) != expected.accountId) return _invalid;
      final org = data['organization'] == null
          ? null : _object(data['organization']);
      final facts = ProfileEntitlementFacts(
        owner: expected,
        accountActive: _flag(data['active']),
        firstLogin: _flag(data['isFirstLogin']),
        organizationId: _optionalText(data['organizationId']),
        nestedOrganizationId: _optionalText(org?['id']),
        organizationActive: org == null ? null : _flag(org['active']),
        userType: _text(data['userType']),
        orgRole: _optionalText(data['orgRole']),
        modules: _list(data['modules']).map((value) {
          final module = _object(value);
          return ProfileModuleFact(
            key: _text(module['key']),
            active: _flag(module['active']),
            granted: _flag(module['granted']),
            packageKey: _optionalText(module['packageKey']),
            action: _optionalText(module['action']),
          );
        }),
        groups: _list(data['groups']).map((value) {
          final group = _object(value);
          return ProfileGroupFact(
            id: _text(group['id']),
            organizationId: _text(group['organizationId']),
            active: _flag(group['active']),
          );
        }),
      );
      return Result.ok(facts);
    } on Object {
      return _invalid;
    }
  }

  static const _invalid = Result<ProfileEntitlementFacts>.error(
    InvalidResponseFailure(),
  );

  static Map<String, Object?> _object(Object? value) {
    if (value is! Map<String, Object?>) {
      throw const FormatException('Invalid profile object.');
    }
    return value;
  }

  static List<Object?> _list(Object? value) {
    if (value is! List<Object?> || value.length > 10000) {
      throw const FormatException('Invalid profile list.');
    }
    return value;
  }

  static String _text(Object? value) {
    if (value is! String ||
        value.isEmpty || value.length > 128 ||
        value.trim() != value ||
        value.codeUnits.any((c) => c < 32 || c == 127)) {
      throw const FormatException('Invalid profile identifier.');
    }
    return value;
  }

  static String? _optionalText(Object? value) =>
      value == null ? null : _text(value);

  static bool _flag(Object? value) {
    if (value is! bool) throw const FormatException('Invalid profile flag.');
    return value;
  }
}
