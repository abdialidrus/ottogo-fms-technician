import '../../../../core/domain/failure/failure.dart';
import '../../../../domain/work_repository.dart';
import '../../../../domain/work_session.dart';
import '../../domain/demo_work_repository.dart';

final class DemoWorkState {
  const DemoWorkState.initial()
    : snapshot = null, busy = false, stale = false,
      failure = null, committedRefreshFailed = false;

  const DemoWorkState._({
    required this.snapshot,
    required this.busy,
    required this.stale,
    this.failure,
    this.committedRefreshFailed = false,
  });

  final DemoWorkSnapshot? snapshot;
  final bool busy;
  final bool stale;
  final Failure? failure;
  final bool committedRefreshFailed;

  bool get loaded => snapshot != null;
  bool get canOpen => loaded && !busy && !stale;
  List<WorkSession> get sessions => snapshot?.sessions ?? const [];
  List<PendingOperation> get pending => snapshot?.pending ?? const [];

  DemoWorkState started() => DemoWorkState._(
    snapshot: snapshot, busy: true, stale: stale,
  );

  DemoWorkState refreshed(DemoWorkSnapshot value) => DemoWorkState._(
    snapshot: value, busy: false, stale: false,
  );

  DemoWorkState failed(Failure reason, {
    required bool invalidateSnapshot,
    bool afterCommit = false,
  }) => DemoWorkState._(
    snapshot: snapshot, busy: false,
    stale: stale || invalidateSnapshot,
    failure: reason, committedRefreshFailed: afterCommit,
  );
}
