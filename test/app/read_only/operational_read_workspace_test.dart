import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/app/read_only/operational_read_workspace.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/network/api_client.dart';
import 'package:ottogo_fms_technician/core/network/api_config.dart';
import 'package:ottogo_fms_technician/core/session/domain/profile_entitlement_facts.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/workspace_admission.dart';
import 'package:ottogo_fms_technician/domain/vehicle_download.dart';

void main() {
  test('matching fixture facts never authorize operational token access', () async {
    final owner = AccountStoreIdentity(environment: StorageEnvironment.development,
      apiBase: Uri.parse('https://session-fixture.example.invalid/api/'), accountId: 'synthetic-a');
    final scope = WorkspaceIdentity(owner: owner, organizationId: 'org-a',
      groupId: 'group-a', epoch: 'epoch-a');
    final admission = WorkspaceAdmission();
    final ticket = admission.activate(scope);
    final client = ApiClient(config: ApiConfig(baseUrl: owner.apiBase.toString()));
    addTearDown(client.close);
    var tokenReads = 0;
    final workspace = OperationalReadWorkspace(client: client, admission: admission, ticket: ticket,
      facts: ProfileEntitlementFacts(owner: owner, accountActive: true, firstLogin: false,
        organizationId: 'org-a', nestedOrganizationId: 'org-a', organizationActive: true,
        userType: 'SYNTHETIC_TECHNICIAN', orgRole: null,
        modules: const [ProfileModuleFact(key: 'fixture.vehicle.read', active: true,
          granted: true, packageKey: 'fixture.inventory', action: 'read')],
        groups: const [ProfileGroupFact(id: 'group-a', organizationId: 'org-a', active: true)]),
      isSessionCurrent: () => true, token: () { tokenReads++; return null; },
      clock: () => DateTime.utc(2026, 12, 9));
    addTearDown(workspace.drain);
    final result = await workspace.vehicles();
    expect(result, isA<Err<VehicleSnapshot>>());
    expect((result as Err<VehicleSnapshot>).failure, isA<AuthorizationFailure>());
    expect(tokenReads, 0);
    expect(workspace.mayExpose(TechnicianOperation.vehicleRead), false);
    await workspace.drain();
    expect(await workspace.vehicles(), isA<Err<VehicleSnapshot>>());
    expect(tokenReads, 0);
  });
}
