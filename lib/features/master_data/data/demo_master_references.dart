import '../../../domain/master_data.dart';
import '../../../domain/vehicle_download.dart';
import '../domain/master_bundle_rows.dart';
import '../domain/master_reference_catalog.dart';

/// Fixed synthetic references shared with the demo vehicle catalog.
abstract final class DemoMasterReferences {
  static const organization = Organization(id: 'demo-org',
    name: 'Demo Organization', code: 'DEMO-ORG', active: true);
  static const truck = VehicleType(id: 'demo-type-truck',
    code: 'DEMO-TRUCK', name: 'Demo truck', active: true);
  static const utility = VehicleType(id: 'demo-type-utility',
    code: 'DEMO-UTILITY', name: 'Demo utility', active: true);
  static const truckModel = VehicleModel(id: 'demo-model-truck',
    brand: 'Demo', model: 'Truck 200', active: true, tankCapacityL: 200);
  static const utilityModel = VehicleModel(id: 'demo-model-utility',
    brand: 'Demo', model: 'Utility 120', active: true, tankCapacityL: 120);
  static const sourceId = 'demo-source-tracker';

  static MasterReferenceCatalog catalog(VehicleWorkspace workspace) {
    if (workspace.account.origin != 'https://vehicle-preview.example.invalid' ||
        workspace.account.accountId != 'demo-vehicle-account' ||
        workspace.account.scopeKey != 'demo-vehicle-scope' ||
        workspace.organizationId != organization.id || workspace.groupId != 'demo-group') {
      throw ArgumentError('Synthetic master reference scope required.');
    }
    return MasterReferenceCatalog(workspace: workspace,
      organization: MasterReferenceCatalog.organizationReference(organization),
      models: [MasterReferenceCatalog.modelReference(truckModel),
        MasterReferenceCatalog.modelReference(utilityModel)],
      types: [MasterReferenceCatalog.typeReference(truck),
        MasterReferenceCatalog.typeReference(utility)],
      sources: [MasterDataSourceRow(id: sourceId, name: 'Demo tracker source',
        code: 'DEMO-SOURCE', type: 'DEMO')],
      observedAt: DateTime.utc(2026, 12, 4));
  }
}
