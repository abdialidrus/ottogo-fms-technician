import 'package:sqflite/sqflite.dart';
import '../domain/sync_operation.dart';
import '../domain/work_repository.dart';

/// Durable state is stored beside the original outbox. Demo application
/// constructs this with dispatchEnabled=false; no transport is installed.
class SqliteSyncStore implements SyncStore {
  SqliteSyncStore(this._db, {this.dispatchEnabled = false});
  final Database _db;
  final bool dispatchEnabled;

  static Future<void> addColumns(DatabaseExecutor db) async {
    await db.execute("ALTER TABLE sync_outbox ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'blocked'");
    await db.execute('ALTER TABLE sync_outbox ADD COLUMN attempts INTEGER NOT NULL DEFAULT 0');
    await db.execute('ALTER TABLE sync_outbox ADD COLUMN attempt_token TEXT');
    await db.execute('ALTER TABLE sync_outbox ADD COLUMN next_attempt_at TEXT');
    await db.execute('ALTER TABLE sync_outbox ADD COLUMN receipt TEXT');
    await db.execute('ALTER TABLE sync_outbox ADD COLUMN reason_code TEXT');
    await db.execute('CREATE INDEX sync_state_idx ON sync_outbox(sync_status, created_at)');
  }

  static SyncSnapshot _snapshot(Map<String, Object?> row) => SyncSnapshot(
    status: SyncStatus.values.byName(row['sync_status'] as String),
    attempts: row['attempts'] as int,
    attemptToken: row['attempt_token'] as String?,
    nextAttemptAt: row['next_attempt_at'] == null ? null :
      DateTime.parse(row['next_attempt_at'] as String),
    receipt: row['receipt'] as String?, reasonCode: row['reason_code'] as String?,
  );

  static Map<String, Object?> _fields(SyncSnapshot s) => {
    'sync_status': s.status.name, 'attempts': s.attempts,
    'attempt_token': s.attemptToken, 'next_attempt_at': s.nextAttemptAt?.toUtc().toIso8601String(),
    'receipt': s.receipt, 'reason_code': s.reasonCode,
  };

  Future<List<PendingOperation>> list() => listFrom(_db);

  /// Allows the demo work repository to read both lists in one transaction.
  static Future<List<PendingOperation>> listFrom(DatabaseExecutor executor) async {
    final rows = await executor.query('sync_outbox', columns: [
      'id', 'session_id', 'created_at', 'sync_status', 'attempts',
      'attempt_token', 'next_attempt_at', 'receipt', 'reason_code',
    ], orderBy: 'created_at ASC, id ASC');
    return rows.map((r) => PendingOperation(id: r['id'] as String,
      sessionId: r['session_id'] as String,
      createdAt: DateTime.parse(r['created_at'] as String),
      sync: _snapshot(r))).toList(growable: false);
  }

  void _requireDispatch() {
    if (!dispatchEnabled) throw StateError('Dispatch disabled.');
  }

  Future<SyncSnapshot> _load(Transaction tx, String id) async {
    final rows = await tx.query('sync_outbox', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) throw StateError('Operation not found.');
    return _snapshot(rows.single);
  }

  Future<void> _write(Transaction tx, String id, SyncSnapshot snapshot) async {
    final count = await tx.update('sync_outbox', _fields(snapshot),
      where: 'id = ?', whereArgs: [id]);
    if (count != 1) throw StateError('Operation not found.');
  }

  /// Requires explicit verified-adapter authorization; not reachable from UI.
  Future<void> releaseBlocked(String id) async {
    _requireDispatch();
    await _db.transaction((tx) async => _write(tx, id, (await _load(tx, id)).release()));
  }

  @override
  Future<ClaimedOperation?> claimNext({required String token, required DateTime now}) async {
    if (!dispatchEnabled) return null;
    return _db.transaction((tx) async {
      // Serialize dispatch: only one durable in-flight operation per store.
      final active = await tx.query('sync_outbox', columns: ['id'],
        where: 'sync_status = ?', whereArgs: [SyncStatus.inFlight.name], limit: 1);
      if (active.isNotEmpty) return null;
      final rows = await tx.query('sync_outbox',
        where: 'sync_status = ? OR sync_status = ?',
        whereArgs: [SyncStatus.pending.name, SyncStatus.retryScheduled.name],
        orderBy: 'created_at ASC, id ASC');
      for (final row in rows) {
        final snapshot = _snapshot(row);
        if (!snapshot.isEligible(now)) continue;
        final id = row['id'] as String;
        await _write(tx, id, snapshot.claim(token, now));
        return ClaimedOperation(id: id, token: token, payload: row['payload'] as String);
      }
      return null;
    });
  }

  @override
  Future<void> settle(String id, String token, SyncOutcome outcome, DateTime now) async {
    _requireDispatch();
    await _db.transaction((tx) async {
      await _write(tx, id, (await _load(tx, id)).settle(token, outcome, now));
    });
  }

  /// Only call at exclusive process startup, before creating any dispatcher.
  /// No retries are scheduled by recovery, even if a request never reached server.
  Future<void> recoverInterrupted() async {
    await _db.transaction((tx) async {
      final rows = await tx.query('sync_outbox', where: 'sync_status = ?',
        whereArgs: [SyncStatus.inFlight.name]);
      for (final row in rows) {
        await _write(tx, row['id'] as String, _snapshot(row).recoverInterrupted());
      }
    });
  }

  /// Outcome must originate from verified server reconciliation, not user guess.
  Future<void> reconcile(String id, SyncOutcome outcome, DateTime now) async {
    _requireDispatch();
    await _db.transaction((tx) async {
      await _write(tx, id, (await _load(tx, id)).reconcile(outcome, now));
    });
  }
}
