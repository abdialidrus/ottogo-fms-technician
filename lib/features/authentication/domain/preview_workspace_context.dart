import '../../../domain/auth.dart';

/// Reviewable profile context only. Deliberately not WorkspaceIdentity,
/// MasterScope, an entitlement epoch, a transport credential or permission.
enum PreviewWorkspaceBlock {
  inactiveAccount,
  firstLogin,
  organizationUnconfirmed,
  organizationMismatch,
  organizationInactive,
  noMatchingGroup,
}

bool _validId(String? id) {
  if (id == null || id == '.' || id == '..') return false;
  final match = RegExp(r'^[A-Za-z0-9._~-]{1,128}$').firstMatch(id);
  return match != null && match.end == id.length;
}

/// Conservative projection from the exact profile object. Never treats group
/// membership as authorization, or guesses a group from names/roles.
final class PreviewWorkspaceOptions {
  PreviewWorkspaceOptions(this.profile);

  final AccountProfile profile;

  PreviewWorkspaceBlock? get block {
    if (!profile.identity.active || !_validId(profile.identity.id)) {
      return PreviewWorkspaceBlock.inactiveAccount;
    }
    if (profile.identity.isFirstLogin) return PreviewWorkspaceBlock.firstLogin;
    final flat = profile.reportedOrganizationId;
    final nested = profile.nestedOrganizationId;
    if (!_validId(flat) || !_validId(nested)) {
      return PreviewWorkspaceBlock.organizationUnconfirmed;
    }
    if (flat != nested) return PreviewWorkspaceBlock.organizationMismatch;
    if (profile.organizationActive != true) {
      return PreviewWorkspaceBlock.organizationInactive;
    }
    return _matchingGroups().isEmpty ? PreviewWorkspaceBlock.noMatchingGroup : null;
  }

  List<AccountGroup> _matchingGroups() {
    final counts = <String, int>{};
    for (final group in profile.groups) {
      counts.update(group.id, (count) => count + 1, ifAbsent: () => 1);
    }
    return List.unmodifiable(profile.groups.where((group) =>
      _validId(group.id) &&
      group.active &&
      group.organizationId == profile.reportedOrganizationId &&
      counts[group.id] == 1));
  }

  List<AccountGroup> get groups => block == null
    ? _matchingGroups() : const [];

  PreviewWorkspaceContext? select(AccountGroup candidate) {
    if (!groups.any((group) => identical(group, candidate))) return null;
    return PreviewWorkspaceContext._(profile, candidate);
  }
}

/// Ephemeral selected profile context. No API client consumes this value.
final class PreviewWorkspaceContext {
  const PreviewWorkspaceContext._(this.profile, this.group);

  final AccountProfile profile;
  final AccountGroup group;

  String get accountId => profile.identity.id;
  String get organizationId => group.organizationId;
  String get groupId => group.id;

  @override
  String toString() => 'PreviewWorkspaceContext(redacted)';
}
