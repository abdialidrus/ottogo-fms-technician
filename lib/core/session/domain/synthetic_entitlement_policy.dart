import '../../storage/domain/storage_identity.dart';
import 'profile_entitlement_facts.dart';

/// Test-only policy: labels below are explicitly invented fixture labels,
/// not FMS permissions. Only the reserved fixture origin/accounts and fixed
/// fixture workspace/epoch can reach a candidate result. No writes, export,
/// BAST finalization or other operation admitted even in this rehearsal.
abstract final class SyntheticEntitlementPolicy {
  static EntitlementDecision evaluate(
    ProfileEntitlementFacts facts,
    WorkspaceIdentity scope,
    TechnicianOperation operation,
  ) {
    const deny = EntitlementDecision.denied;
    final owner = facts.owner;
    if (owner != scope.owner ||
        owner.environment != StorageEnvironment.development ||
        owner.apiBase != Uri.parse('https://session-fixture.example.invalid/api/') ||
        (owner.accountId != 'synthetic-a' && owner.accountId != 'synthetic-b') ||
        scope.organizationId != 'org-a' ||
        scope.groupId != 'group-a' ||
        scope.epoch != 'epoch-a' ||
        !facts.accountActive || facts.firstLogin ||
        facts.organizationActive != true ||
        facts.organizationId != scope.organizationId ||
        facts.nestedOrganizationId != scope.organizationId ||
        facts.userType != 'SYNTHETIC_TECHNICIAN') {
      return deny;
    }

    // Reject duplicate or foreign group evidence, including contradictory
    // inactive entries. A group match alone never grants a capability.
    final groups = <String>{};
    var member = false;
    for (final group in facts.groups) {
      if (group.organizationId != scope.organizationId ||
          !_identifier(group.id) || !groups.add(group.id)) {
        return deny;
      }
      if (group.id == scope.groupId && group.active) member = true;
    }
    if (!member) return deny;

    final keys = <String>{};
    for (final module in facts.modules) {
      if (!_identifier(module.key) || !keys.add(module.key)) return deny;
    }

    final String? requiredKey = switch (operation) {
      TechnicianOperation.vehicleRead => 'fixture.vehicle.read',
      TechnicianOperation.gpsRead => 'fixture.gps.read',
      _ => null,
    };
    if (requiredKey == null) return deny;
    for (final module in facts.modules) {
      if (module.key == requiredKey &&
          module.packageKey == 'fixture.inventory' &&
          module.action == 'read' &&
          module.active && module.granted) {
        return EntitlementDecision.syntheticCandidateOnly;
      }
    }
    return deny;
  }

  static bool _identifier(String value) {
    final match = RegExp(r'^[A-Za-z0-9._~-]{1,128}$').firstMatch(value);
    return match != null && match.end == value.length &&
        value != '.' && value != '..';
  }
}
