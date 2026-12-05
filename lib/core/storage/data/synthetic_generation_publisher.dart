import 'package:drift/drift.dart';

import '../domain/storage_identity.dart';
import '../domain/workspace_admission.dart';
import 'candidate_schema_database.dart';

enum FixtureCoverage { unknown, partial, complete }

enum FixturePublicationOutcome {
  denied,
  busy,
  committedCurrent,
  committedHidden,
  requiresReview,
}

/// Metadata-only synthetic generation. No real data or proof of completeness.
final class FixtureGeneration {
  FixtureGeneration({
    required this.id,
    required this.coverage,
    required this.count,
    required this.observedAtMs,
  }) {
    final match = RegExp(r'^[A-Za-z0-9_-]{1,128}$').firstMatch(id);
    if (match == null || match.end != id.length ||
        count < 0 || observedAtMs < 0) {
      throw ArgumentError('Invalid synthetic generation.');
    }
  }

  final String id;
  final FixtureCoverage coverage;
  final int count;
  final int observedAtMs;
}

final class _Abort implements Exception {
  const _Abort();
}

/// One owner for an isolated, synthetic in-memory DB. No operational
/// composition, writes, payloads, lease or multi-process guarantee.
/// Never share this database with another writer. The test barriers can
/// simulate revocation, not perform database or application side effects.
final class SyntheticGenerationPublisher {
  SyntheticGenerationPublisher(
    this._db, {
    Future<void> Function()? beforePointerForTest,
    Future<void> Function()? afterCommitForTest,
  }) : _beforePointer = beforePointerForTest,
       _afterCommit = afterCommitForTest;

  final CandidateSchemaDatabase _db;
  final Future<void> Function()? _beforePointer;
  final Future<void> Function()? _afterCommit;
  final _admission = WorkspaceAdmission();
  bool _busy = false;
  bool _reviewRequired = false;

  bool get reviewRequired => _reviewRequired;

  WorkspaceTicket? activate(WorkspaceIdentity scope) {
    if (_busy || _reviewRequired ||
        scope.owner != CandidateSchemaDatabase.fixtureBinding.owner) {
      return null;
    }
    return _admission.activate(scope);
  }

  /// Immediately hides old projections. Does not claim that an already
  /// submitted asynchronous SQLite commit can be cancelled.
  void invalidate() => _admission.invalidate();

  bool mayExpose(WorkspaceTicket ticket) =>
      !_busy && !_reviewRequired &&
      _admission.accepts(ticket, ticket.workspace);

  /// expectedPrevious is the exact previously observed pointer, or null if
  /// absent. All SQL uses the full partition and fixed synthetic dataset.
  Future<FixturePublicationOutcome> publish(
    WorkspaceTicket ticket,
    FixtureGeneration next, {
    required String? expectedPrevious,
  }) async {
    if (_busy) return FixturePublicationOutcome.busy;
    if (_reviewRequired ||
        !_admission.accepts(ticket, ticket.workspace)) {
      return FixturePublicationOutcome.denied;
    }
    _busy = true;
    final scope = ticket.workspace;
    final key = <Object>[
      CandidateSchemaDatabase.fixtureBinding.storeId.value,
      scope.organizationId,
      scope.groupId,
      scope.epoch,
      'synthetic',
    ];
    try {
      await _db.transaction(() async {
        _requireCurrent(ticket);
        final previous = await _db.customSelect(
          'SELECT generation_id FROM active_dataset_generations '
          'WHERE store_id = ? AND organization_id = ? AND group_id = ? '
          'AND entitlement_epoch = ? AND dataset_kind = ?',
          variables: key.map((v) => Variable<String>(v as String)).toList(),
        ).getSingleOrNull();
        _requireCurrent(ticket);
        if (previous?.read<String>('generation_id') != expectedPrevious ||
            next.id == expectedPrevious) {
          throw const _Abort();
        }
        await _db.customStatement(
          'INSERT INTO dataset_generations '
          '(store_id, organization_id, group_id, entitlement_epoch, '
          'dataset_kind, generation_id, coverage, record_count, observed_at_ms) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [...key, next.id, next.coverage.name, next.count, next.observedAtMs],
        );
        await _beforePointer?.call();
        _requireCurrent(ticket);
        await _db.customStatement(
          'INSERT INTO active_dataset_generations '
          '(store_id, organization_id, group_id, entitlement_epoch, '
          'dataset_kind, generation_id) VALUES (?, ?, ?, ?, ?, ?) '
          'ON CONFLICT (store_id, organization_id, group_id, entitlement_epoch, '
          'dataset_kind) DO UPDATE SET generation_id = excluded.generation_id',
          [...key, next.id],
        );
        _requireCurrent(ticket);
      });
      // Transaction future completion is the only local commit evidence.
      // Revocation can occur after final in-transaction check, before/during
      // commit acknowledgement. Never expose that result in a new session.
      await _afterCommit?.call();
      return _admission.accepts(ticket, scope)
          ? FixturePublicationOutcome.committedCurrent
          : FixturePublicationOutcome.committedHidden;
    } on Object {
      // Conservatively classify even expected rollback exceptions as needing
      // review. Do not infer durable rollback from an exception alone.
      _reviewRequired = true;
      _admission.invalidate();
      return FixturePublicationOutcome.requiresReview;
    } finally {
      _busy = false;
    }
  }

  void _requireCurrent(WorkspaceTicket ticket) {
    if (!_admission.accepts(ticket, ticket.workspace)) throw const _Abort();
  }
}
