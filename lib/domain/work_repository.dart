import 'work_session.dart';
import 'sync_operation.dart';

class PendingOperation {
  const PendingOperation({required this.id, required this.sessionId,
    required this.createdAt, this.sync = const SyncSnapshot(status: SyncStatus.blocked)});
  final String id, sessionId;
  final DateTime createdAt;
  final SyncSnapshot sync;
}

abstract interface class WorkRepository {
  Future<List<WorkSession>> list();
  Future<void> saveDraft(WorkSession session);
  Future<void> complete(WorkSession session);
  Future<List<PendingOperation>> pending();
}
