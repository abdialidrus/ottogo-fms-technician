import '../../storage/domain/storage_identity.dart';

/// Local operation vocabulary, NOT backend permission keys or dispatch grants.
enum TechnicianOperation {
  masterRead,
  vehicleRead,
  gpsRead,
  assignmentHistoryRead,
  meterRead,
  meterUpdate,
  hourmeterCalibrate,
  odometerCalibrate,
  attachDevice,
  detachDevice,
  syncOdometer,
  fuelRead,
  fuelPointAppend,
  fuelPointUpdate,
  technicalFapRead,
  bastRead,
  documentPdfExport,
  bastFinalize,
}

final class ProfileModuleFact {
  const ProfileModuleFact({
    required this.key,
    required this.active,
    required this.granted,
    required this.packageKey,
    required this.action,
  });

  final String key;
  final bool active;
  final bool granted;
  final String? packageKey;
  final String? action;

  @override
  String toString() => 'ProfileModuleFact(redacted)';
}

final class ProfileGroupFact {
  const ProfileGroupFact({
    required this.id,
    required this.organizationId,
    required this.active,
  });

  final String id;
  final String organizationId;
  final bool active;

  @override
  String toString() => 'ProfileGroupFact(redacted)';
}

/// Minimal data for entitlement assessment. Retain both organization IDs
/// separately. Never derive a permission from a role name or feature label.
/// These facts are not proof of profile provenance or freshness.
final class ProfileEntitlementFacts {
  ProfileEntitlementFacts({
    required this.owner,
    required this.accountActive,
    required this.firstLogin,
    required this.organizationId,
    required this.nestedOrganizationId,
    required this.organizationActive,
    required this.userType,
    required this.orgRole,
    required Iterable<ProfileModuleFact> modules,
    required Iterable<ProfileGroupFact> groups,
  }) : modules = List.unmodifiable(modules),
       groups = List.unmodifiable(groups);

  final AccountStoreIdentity owner;
  final bool accountActive;
  final bool firstLogin;
  final String? organizationId;
  final String? nestedOrganizationId;
  final bool? organizationActive;
  final String userType;
  final String? orgRole;
  final List<ProfileModuleFact> modules;
  final List<ProfileGroupFact> groups;

  @override
  String toString() => 'ProfileEntitlementFacts(redacted)';
}

enum EntitlementDecision {
  denied,
  syntheticCandidateOnly,
}

/// No production permission mapping exists. Even known profile facts and
/// approved product scope do not authorize a real operation.
abstract final class OperationalEntitlementPolicy {
  static EntitlementDecision evaluate(
    ProfileEntitlementFacts facts,
    WorkspaceIdentity scope,
    TechnicianOperation operation,
  ) => EntitlementDecision.denied;

  /// Requires a separately reviewed operational mapping. No allow branch.
  static bool permitsRead(ProfileEntitlementFacts facts, WorkspaceIdentity scope,
    TechnicianOperation operation) => false;
}
