import '../../domain/failure/failure.dart';
import '../../domain/result/result.dart';
import 'storage_identity.dart';

/// Non-serializable, owner-bound in-process identity. Re-entering the same
/// workspace must mint a new ticket even if the entitlement epoch is equal.
final class WorkspaceTicket {
  const WorkspaceTicket._(this.workspace);
  final WorkspaceIdentity workspace;
}

/// Rehearsal only. Future session coordinator supplies admitted scope.
/// This is not an auth source, lease, transaction lock or write guard.
final class WorkspaceAdmission {
  WorkspaceTicket? _current;

  WorkspaceTicket activate(WorkspaceIdentity workspace) {
    final ticket = WorkspaceTicket._(workspace);
    _current = ticket;
    return ticket;
  }

  void invalidate() => _current = null;

  bool accepts(WorkspaceTicket ticket, WorkspaceIdentity requested) =>
      identical(ticket, _current) && ticket.workspace == requested;

  /// For read-only staged work. Drop results after invalidation/switch.
  /// Caller must recheck immediately at synchronous publication; no writes,
  /// state publication or side effects are permitted inside the callback.
  Future<Result<T>> stageRead<T>(
    WorkspaceTicket ticket,
    WorkspaceIdentity requested,
    Future<Result<T>> Function() read,
  ) async {
    if (!accepts(ticket, requested)) {
      return const Result.error(AuthorizationFailure());
    }
    try {
      final result = await read();
      if (!accepts(ticket, requested)) {
        return const Result.error(CancelledFailure());
      }
      return result;
    } on Object {
      return accepts(ticket, requested)
          ? const Result.error(StorageFailure())
          : const Result.error(CancelledFailure());
    }
  }
}
