import 'work_session.dart';

class PendingOperation {
  const PendingOperation({required this.id, required this.sessionId,
    required this.createdAt});
  final String id, sessionId;
  final DateTime createdAt;
}

abstract interface class WorkRepository {
  Future<List<WorkSession>> list();
  Future<void> saveDraft(WorkSession session);
  Future<void> complete(WorkSession session);
  Future<List<PendingOperation>> pending();
}
