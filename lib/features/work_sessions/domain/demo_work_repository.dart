import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../domain/work_repository.dart';
import '../../../domain/work_session.dart';
import '../../fuel_calibration/domain/demo_fuel_draft_store.dart';

/// Read-only combined local projection. Never evidence of server state.
final class DemoWorkSnapshot {
  DemoWorkSnapshot({
    required Iterable<WorkSession> sessions,
    required Iterable<PendingOperation> pending,
    this.fuelDrafts,
  }) : sessions = List<WorkSession>.unmodifiable(sessions),
       pending = List<PendingOperation>.unmodifiable(pending);

  final List<WorkSession> sessions;
  final List<PendingOperation> pending;
  /// Null for legacy test adapters without fuel support. Err means unknown,
  /// never an empty or successful read.
  final Result<DemoFuelDraftSummary>? fuelDrafts;
}

final class SaveDemoWorkParams {
  const SaveDemoWorkParams({required this.session, required this.complete});

  final WorkSession session;
  final bool complete;
}

/// A confirmed local transaction, independent of subsequent list refresh.
/// Revision is known from the existing transactional repository contract.
final class LocalWorkReceipt {
  const LocalWorkReceipt({
    required this.revision,
    required this.completedLocally,
    this.refreshFailure,
  });

  final int revision;
  final bool completedLocally;
  final Failure? refreshFailure;

  LocalWorkReceipt withRefreshFailure(Failure failure) => LocalWorkReceipt(
    revision: revision,
    completedLocally: completedLocally,
    refreshFailure: failure,
  );
}

abstract interface class DemoWorkRepository {
  Future<Result<DemoWorkSnapshot>> load();
  Future<Result<LocalWorkReceipt>> save(SaveDemoWorkParams params);
}
