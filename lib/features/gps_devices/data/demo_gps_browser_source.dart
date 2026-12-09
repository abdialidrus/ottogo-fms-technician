import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../domain/device_download.dart';
import '../../../domain/gps_device.dart';
import '../../../domain/vehicle_download.dart';
import '../../device_assignment/data/demo_vehicle_operations.dart';
import '../../master_data/data/demo_master_references.dart';
import '../domain/gps_browser_source.dart';

/// Explicit demo only; shares exact fixture IDs with vehicles and inventory.
final class DemoGpsBrowserSource implements GpsBrowserSource {
  DemoGpsBrowserSource(this.catalog) {
    final assigned = catalog.vehicleById('demo-assigned').device!;
    _devices = List.unmodifiable([
      for (final summary in [assigned,
        for (final id in DemoVehicleOperations.proposalIds)
          VehicleDeviceSummary(id: id, active: true,
            externalId: catalog.deviceLabel(id), model: 'Demo tracker',
            dataSourceId: DemoMasterReferences.sourceId, sensors: [])])
        GpsDevice(summary: summary, groups: const [DeviceGroup(id: 'demo-group',
          organizationId: 'demo-org', active: true, name: 'Demo Group')]),
    ]);
  }

  final DemoVehicleOperations catalog;
  late final List<GpsDevice> _devices;
  @override
  DeviceScope get scope => DeviceScope(account: catalog.workspace.account,
    organizationId: catalog.workspace.organizationId, groupId: catalog.workspace.groupId!);
  @override
  bool get isCurrent => true;
  @override
  Future<Result<GpsBrowserSnapshot>> list() async {
    final at = DateTime.utc(2026, 12, 4);
    return Result.ok(GpsBrowserSnapshot(candidate: DeviceDownloadCandidate(
      scope: scope, downloadedAt: at, devices: _devices,
      unassigned: [for (final device in _devices)
        if (DemoVehicleOperations.proposalIds.contains(device.id))
          UnassignedDevice(id: device.id, active: device.active,
            externalId: device.externalId, model: device.summary.model)]),
      vehicles: VehicleSnapshot(workspace: catalog.workspace,
        downloadedAt: at, vehicles: catalog.vehicles)));
  }
  @override
  Future<Result<GpsDevice>> detail(String id) async {
    final matches = _devices.where((d) => d.id == id).toList();
    return matches.length == 1 ? Result.ok(matches.single)
      : const Result.error(NotFoundFailure());
  }
}
