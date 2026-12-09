import '../../../domain/device_assignment.dart';
import '../../../domain/inventory.dart';
import '../../../domain/master_data.dart';
import '../../../domain/vehicle.dart';
import '../../../domain/vehicle_download.dart';
import '../../master_data/data/demo_master_references.dart';

/// Shared fabricated catalog for explicit demo composition only.
final class DemoVehicleOperations {
  DemoVehicleOperations() {
    vehicles = List.unmodifiable([
      Vehicle(id: 'demo-assigned', organizationId: 'demo-org',
        groupIds: ['demo-group'], active: true, plateNumber: 'DEMO-UNIT-001',
        organization: DemoMasterReferences.organization,
        type: DemoMasterReferences.truck, model: DemoMasterReferences.truckModel,
        meter: const VehicleMeter(vehicleId: 'demo-assigned',
          hourMeter: 1250.5, currentOdometerKm: 42800),
        device: VehicleDeviceSummary(id: 'demo-gps-1', active: true,
          externalId: 'DEMO-GPS-001', model: 'Demo tracker',
          dataSourceId: DemoMasterReferences.sourceId, sensors: [])),
      Vehicle(id: 'demo-unassigned', organizationId: 'demo-org',
        groupIds: ['demo-group'], active: true, plateNumber: 'DEMO-UNIT-002',
        organization: DemoMasterReferences.organization,
        type: DemoMasterReferences.utility, model: DemoMasterReferences.utilityModel,
        meter: const VehicleMeter(vehicleId: 'demo-unassigned',
          hourMeter: 680, currentOdometerKm: 15200)),
    ]);
  }

  final workspace = VehicleWorkspace(
    account: MasterScope(origin: 'https://vehicle-preview.example.invalid',
      accountId: 'demo-vehicle-account', scopeKey: 'demo-vehicle-scope'),
    organizationId: 'demo-org', groupId: 'demo-group');
  late final List<Vehicle> vehicles;
  static const proposedDeviceId = 'demo-gps-2';
  static const proposedDeviceLabel = 'DEMO-GPS-002';
  static const sampleSite = 'DEMO SITE';
  static const proposalIds = ['demo-gps-2', 'demo-gps-3'];

  List<InventoryEntry> get inventorySeeds {
    final at = DateTime.utc(2026, 12, 4);
    return List.unmodifiable([
      InventoryEntry(id: 'synthetic-vehicle-baseline-v1', kind: InventoryKind.vehicle,
        identifier: 'DEMO-UNIT-001', site: sampleSite, label: 'Demo vehicle 1', updatedAt: at),
      InventoryEntry(id: 'synthetic-vehicle-baseline-v2', kind: InventoryKind.vehicle,
        identifier: 'DEMO-UNIT-002', site: sampleSite, label: 'Demo vehicle 2', updatedAt: at),
      InventoryEntry(id: 'synthetic-device-baseline-v1', kind: InventoryKind.device,
        identifier: 'DEMO-GPS-001', site: sampleSite, label: 'Demo tracker 1', updatedAt: at),
      InventoryEntry(id: 'synthetic-device-baseline-v2', kind: InventoryKind.device,
        identifier: proposedDeviceLabel, site: sampleSite, label: 'Demo tracker 2', updatedAt: at),
      InventoryEntry(id: 'synthetic-device-baseline-v3', kind: InventoryKind.device,
        identifier: 'DEMO-GPS-003', site: sampleSite, label: 'Demo tracker 3', updatedAt: at),
    ]);
  }

  Vehicle? vehicleForEntry(InventoryEntry entry) {
    if (entry.kind != InventoryKind.vehicle || entry.site != sampleSite) return null;
    return switch ((entry.id, entry.identifier)) {
      ('synthetic-vehicle-baseline-v1', 'DEMO-UNIT-001') => vehicles[0],
      ('synthetic-vehicle-baseline-v2', 'DEMO-UNIT-002') => vehicles[1],
      _ => null,
    };
  }

  Vehicle vehicleById(String id) => vehicles.singleWhere((v) => v.id == id);

  String deviceLabel(String? id) => switch (id) {
    'demo-gps-1' => 'DEMO-GPS-001',
    proposedDeviceId => proposedDeviceLabel,
    'demo-gps-3' => 'DEMO-GPS-003',
    _ => '—',
  };

  String? deviceForEntry(InventoryEntry entry) {
    if (entry.kind != InventoryKind.device || entry.site != sampleSite) return null;
    return switch ((entry.id, entry.identifier)) {
      ('synthetic-device-baseline-v1', 'DEMO-GPS-001') => 'demo-gps-1',
      ('synthetic-device-baseline-v2', 'DEMO-GPS-002') => proposedDeviceId,
      ('synthetic-device-baseline-v3', 'DEMO-GPS-003') => 'demo-gps-3',
      _ => null,
    };
  }

  AdjustmentHistory adjustmentHistory(Vehicle vehicle) {
    if (!vehicles.any((v) => identical(v, vehicle))) {
      throw ArgumentError('Unknown demo vehicle.');
    }
    final meter = vehicle.meter;
    return AdjustmentHistory(vehicleId: vehicle.id, total: 1, items: [
      AdjustmentLog(id: 'demo-log-${vehicle.id}', createdAt: DateTime.utc(2026, 12, 3),
        oldHourMeter: meter.hourMeter! - 10, newHourMeter: meter.hourMeter,
        oldOdometerKm: meter.currentOdometerKm! - 50,
        newOdometerKm: meter.currentOdometerKm),
    ]);
  }

  DeviceAssignmentHistory history(Vehicle vehicle) {
    if (!vehicles.any((v) => identical(v, vehicle))) {
      throw ArgumentError('Unknown demo vehicle.');
    }
    final assigned = vehicle.id == 'demo-assigned';
    final numericId = assigned ? 1 : 2;
    final at = DateTime.utc(2026, 12, 4);
    return DeviceAssignmentHistory(
      identity: HistoryIdentity(workspace: workspace,
        encodedVehicleId: vehicle.id, numericVehicleId: numericId,
        numericOrganizationId: 1),
      fetchedAt: at,
      records: [
        if (assigned)
          DeviceAssignmentRecord(id: 1, vehicleId: numericId,
            deviceId: 1, organizationId: 1, active: true, deviceActive: true,
            assignedAt: DateTime.utc(2026, 11, 20), unassignedAt: null,
            deviceModel: 'Demo tracker', deviceExternalId: 'DEMO-GPS-001'),
        DeviceAssignmentRecord(id: assigned ? 2 : 3, vehicleId: numericId,
          deviceId: 3, organizationId: 1, active: false, deviceActive: true,
          assignedAt: assigned ? DateTime.utc(2026, 10, 1) : DateTime.utc(2026, 9, 1),
          unassignedAt: assigned ? DateTime.utc(2026, 11, 15) : DateTime.utc(2026, 9, 30),
          deviceModel: 'Demo tracker', deviceExternalId: 'DEMO-GPS-003'),
      ],
    );
  }
}
