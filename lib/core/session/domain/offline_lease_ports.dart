import '../../domain/result/result.dart';
import 'offline_lease.dart';

/// Future native local authentication boundary. Must bind fresh user presence
/// to the specific installation, lease, challenge and current session attempt;
/// no cached success, password storage, biometric data or fallback assumed.
/// No implementation or operational registration in M10.3D.
abstract interface class LocalUnlockSource {
  Future<Result<LocalUnlockOutcome>> authenticate(
    OfflineLeaseBinding binding,
    OfflineUnlockChallenge challenge,
  );
}

/// Future trusted clock adapter, including sleep and reboot continuity.
/// A caller-supplied wall clock or Stopwatch alone is not durable evidence.
/// Must fail closed if continuity cannot be established.
abstract interface class LeaseClockSource {
  Future<Result<LeaseClockSample>> observe();
}
