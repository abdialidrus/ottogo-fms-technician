import 'package:sqflite/sqflite.dart';

import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../domain/inventory.dart';
import '../../../domain/work_repository.dart';
import '../../../domain/work_session.dart';
import '../domain/demo_work_repository.dart';

/// Synthetic-only bridge. Retains the existing SQLite transaction and revision
/// checks, rather than recreating persistence rules in presentation.
final class LegacyDemoWorkRepository implements DemoWorkRepository {
  const LegacyDemoWorkRepository(this._repository, {this.readSnapshot});

  /// The actual demo composition supplies a single transactional reader.
  /// The fallback preserves existing fake WorkRepository fixtures.
  final Future<DemoWorkSnapshot> Function()? readSnapshot;

  final WorkRepository _repository;

  @override
  Future<Result<DemoWorkSnapshot>> load() async {
    try {
      final read = readSnapshot;
      if (read != null) return Result.ok(await read());
      final sessions = await _repository.list();
      final pending = await _repository.pending();
      return Result.ok(DemoWorkSnapshot(sessions: sessions, pending: pending));
    } on DatabaseException {
      return const Result.error(StorageFailure());
    } on FormatException {
      return const Result.error(InvalidResponseFailure());
    }
  }

  @override
  Future<Result<LocalWorkReceipt>> save(SaveDemoWorkParams params) async {
    final session = params.session;
    if (session.state != WorkState.draft || session.revision < 0) {
      return const Result.error(InvalidOperationFailure());
    }
    if (params.complete && validateCompletion(session).isNotEmpty) {
      return Result.error(ValidationFailure({
        'work': ['invalid'],
      }));
    }
    try {
      if (params.complete) {
        await _repository.complete(session);
      } else {
        await _repository.saveDraft(session);
      }
      return Result.ok(LocalWorkReceipt(
        revision: session.revision + 1,
        completedLocally: params.complete,
      ));
    } on DraftRevisionConflict {
      return const Result.error(ConflictFailure());
    } on StaleInventoryReference {
      return const Result.error(InvalidOperationFailure());
    } on DatabaseException {
      return const Result.error(StorageFailure());
    } on FormatException {
      return const Result.error(InvalidResponseFailure());
    }
  }
}
