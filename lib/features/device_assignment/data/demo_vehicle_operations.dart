import '../../../domain/device_assignment.dart';
import '../../../domain/master_data.dart';
import '../../../domain/vehicle.dart';
import '../../../domain/vehicle_download.dart';

/// Fabricated catalog independent of actual inventory and authentication.
final class DemoVehicleOperations {
  DemoVehicleOperations() {
    vehicles = List.unmodifiable([
      Vehicle(id: 'demo-assigned', organizationId: 'demo-org',
        groupIds: ['demo-group'], active: true, plateNumber: 'DEMO-UNIT-001',
        meter: const VehicleMeter(vehicleId: 'demo-assigned',
          hourMeter: 1250.5, currentOdometerKm: 42800),
        device: VehicleDeviceSummary(id: 'demo-gps-1', active: true,
          externalId: 'DEMO-GPS-001', model: 'Demo tracker', sensors: [])),
      Vehicle(id: 'demo-unassigned', organizationId: 'demo-org',
        groupIds: ['demo-group'], active: true, plateNumber: 'DEMO-UNIT-002',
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

  String deviceLabel(String? id) => switch (id) {
    'demo-gps-1' => 'DEMO-GPS-001',
    proposedDeviceId => proposedDeviceLabel,
    _ => '—',
  };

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
          assignedAt: DateTime.utc(2026, 10, 1),
          unassignedAt: DateTime.utc(2026, 11, 15),
          deviceModel: 'Demo tracker', deviceExternalId: 'DEMO-GPS-003'),
      ],
    );
  }
}
