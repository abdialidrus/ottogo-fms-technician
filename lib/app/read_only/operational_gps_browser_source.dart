import '../../core/domain/failure/failure.dart';
import '../../core/domain/result/result.dart';
import '../../core/session/domain/profile_entitlement_facts.dart';
import '../../domain/device_download.dart';
import '../../domain/gps_device.dart';
import '../../features/gps_devices/domain/gps_browser_source.dart';
import 'operational_read_workspace.dart';

/// Unregistered. Candidate pagination and actual permission scope remain
/// unverified. A staged response must not become a published UI inventory.
final class OperationalGpsBrowserSource implements GpsBrowserSource {
  const OperationalGpsBrowserSource(this._owner);
  final OperationalReadWorkspace _owner;
  @override
  DeviceScope get scope => _owner.gpsScope;
  @override
  bool get isCurrent => _owner.mayExpose(TechnicianOperation.gpsRead);
  @override
  Future<Result<GpsBrowserSnapshot>> list() async {
    if (!isCurrent) return const Result.error(AuthorizationFailure());
    final result = await _owner.gpsInventory();
    if (!isCurrent) return const Result.error(AuthorizationFailure());
    return switch (result) {
      Err<DeviceDownloadCandidate>(:final failure) => Result.error(failure),
      // Explicit publication gate; cannot upgrade provisional completeness.
      Ok<DeviceDownloadCandidate>() => const Result.error(InvalidOperationFailure()),
    };
  }
  @override
  Future<Result<GpsDevice>> detail(String id) => _owner.gps(id);
}
