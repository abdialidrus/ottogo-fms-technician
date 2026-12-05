import 'dart:async';

import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/storage/domain/workspace_admission.dart';
import 'master_bundle.dart';
import 'master_bundle_ports.dart';
import 'master_bundle_rows.dart';

/// Request context for fabricated pages, not a wire DTO or server cursor.
/// Each request has unique object identity, including when page numbers repeat
/// in different datasets or attempts.
final class SyntheticMasterPageRequest {
  const SyntheticMasterPageRequest._({
    required this.identity,
    required this.kind,
    required this.page,
    required this.limit,
  });

  final MasterBundleIdentity identity;
  final MasterDatasetKind kind;
  final int page;
  final int limit;

  @override
  String toString() => 'SyntheticMasterPageRequest(redacted)';
}

/// Echo the exact request, report page/limit as server metadata for nested
/// pagination or request context for root-total responses. No transport or
/// authenticated provenance. Fake adapter must never use real API data.
final class SyntheticMasterPage {
  factory SyntheticMasterPage({
    required SyntheticMasterPageRequest request,
    required MasterPageEvidence evidence,
    required int page,
    required int limit,
    required int total,
    required Iterable<MasterBundleRow> rows,
  }) {
    final copy = <MasterBundleRow>[];
    // Independent bounded copy: never consume an unbounded iterable.
    for (final row in rows) {
      if (copy.length >= request.limit) {
        throw ArgumentError('Candidate page exceeds requested size.');
      }
      copy.add(row);
    }
    return SyntheticMasterPage._(
      request, evidence, page, limit, total, List.unmodifiable(copy),
    );
  }

  const SyntheticMasterPage._(
    this.request, this.evidence, this.page, this.limit, this.total, this.rows,
  );

  final SyntheticMasterPageRequest request;
  final MasterPageEvidence evidence;
  final int page;
  final int limit;
  final int total;
  final List<MasterBundleRow> rows;

  @override
  String toString() => 'SyntheticMasterPage(redacted)';
}

/// Cooperative cancellation, not proof of transport settlement.
final class MasterRefreshCancellation {
  MasterRefreshCancellation._();
  final _cancelled = Completer<void>();

  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;

  void _cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }
}

abstract interface class SyntheticMasterPageSource {
  Future<Result<SyntheticMasterPage>> fetch(
    SyntheticMasterPageRequest request,
    MasterRefreshCancellation cancellation,
  );
}

final class _StageAbort implements Exception {
  const _StageAbort(this.failure);
  final Failure failure;
}

/// Isolated single-instance staging rehearsal. No DB, Dio, credentials,
/// session policy registration or actual masterRead grant. Caller must use
/// fabricated data only; request echoes cannot prove row authorization.
/// A successful result is structural staging evidence, not a publication
/// receipt. E must own the exact scope/attempt and revalidate publication.
final class SyntheticMasterStagedRefresh implements SyntheticMasterBundleSource {
  SyntheticMasterStagedRefresh({
    required MasterBundlePartition partition,
    required WorkspaceAdmission admission,
    required WorkspaceTicket ticket,
    required SyntheticMasterPageSource source,
    required DateTime Function() clock,
  }) : _partition = partition,
       _admission = admission,
       _ticket = ticket,
       _source = source,
       _clock = clock;

  final MasterBundlePartition _partition;
  final WorkspaceAdmission _admission;
  final WorkspaceTicket _ticket;
  final SyntheticMasterPageSource _source;
  final DateTime Function() _clock;
  MasterRefreshCancellation? _pending;
  bool _revoked = false;

  bool _current(MasterBundleIdentity identity) =>
      !_revoked && identity.partition == _partition &&
      _admission.accepts(_ticket, _partition.workspace);

  /// Permanently revoke this instance and signal any admitted callback.
  /// A pending callback must actually settle; no forced completion or retry.
  /// Session owner must call revoke when invalidating its workspace ticket.
  void revoke() {
    _revoked = true;
    _pending?._cancel();
  }

  void _guard(MasterBundleIdentity identity, MasterRefreshCancellation signal) {
    if (!_current(identity) || signal.isCancelled) {
      signal._cancel();
      throw const _StageAbort(CancelledFailure());
    }
  }

  @override
  Future<Result<MasterBundle>> stage(MasterBundleIdentity identity) async {
    if (!_current(identity)) {
      return const Result.error(AuthorizationFailure());
    }
    if (_pending != null) {
      return const Result.error(InvalidOperationFailure());
    }
    final signal = MasterRefreshCancellation._();
    _pending = signal;
    DateTime? lastObservation;
    var aggregateBytes = 0;

    DateTime observe() {
      _guard(identity, signal);
      final now = _clock();
      _guard(identity, signal); // clock callback may synchronously revoke
      final previous = lastObservation;
      if (!now.isUtc || (previous != null && now.isBefore(previous))) {
        throw const _StageAbort(SecurityFailure());
      }
      lastObservation = now;
      return now;
    }

    try {
      final observations = <MasterDatasetObservation>[];
      for (final kind in MasterDatasetKind.values) {
        final from = observe();
        final root = kind == MasterDatasetKind.dataSources;
        final evidence = root ? MasterPageEvidence.rootTotalRequestContext :
            MasterPageEvidence.nestedServer;
        final initial = root ? 10 : 50;
        final rows = <MasterBundleRow>[];
        final seen = <String>{};
        int? total;
        var effective = initial;
        for (var page = 1; page <= MasterBundleLimits.maxPages; page++) {
          final request = SyntheticMasterPageRequest._(
            identity: identity, kind: kind, page: page, limit: effective,
          );
          _guard(identity, signal);
          final result = await _source.fetch(request, signal);
          _guard(identity, signal);
          final through = observe();
          if (result is Err<SyntheticMasterPage>) {
            throw _StageAbort(result.failure);
          }
          final value = (result as Ok<SyntheticMasterPage>).value;
          if (!identical(value.request, request) || value.evidence != evidence ||
              value.page != page || value.limit < 1 ||
              value.limit > effective || (root && value.limit != initial) ||
              value.total < 0) {
            throw const _StageAbort(InvalidResponseFailure());
          }
          if (total != null &&
              (value.total != total || value.limit != effective)) {
            throw const _StageAbort(ConflictFailure());
          }
          total ??= value.total;
          effective = value.limit;
          // Bound arithmetic before accumulating rows or requesting another
          // page. Root size 10 means at most 2000 observed records.
          if (total > MasterBundleLimits.maxRecordsPerDataset ||
              total > MasterBundleLimits.maxPages * effective) {
            throw const _StageAbort(InvalidOperationFailure());
          }
          final remaining = total - rows.length;
          final requiredCount = remaining < effective ? remaining : effective;
          if (remaining < 0 || value.rows.length != requiredCount) {
            throw const _StageAbort(ConflictFailure());
          }
          for (final row in value.rows) {
            if (row.kind != kind) {
              throw const _StageAbort(InvalidResponseFailure());
            }
            if (!seen.add(row.id)) {
              throw const _StageAbort(ConflictFailure());
            }
            aggregateBytes += row.logicalBytes;
            if (aggregateBytes > MasterBundleLimits.maxLogicalPayloadBytes) {
              throw const _StageAbort(InvalidOperationFailure());
            }
            rows.add(row);
          }
          if (rows.length == total) {
            observations.add(MasterDatasetObservation(
              manifest: MasterDatasetManifest(
                identity: identity, kind: kind,
                coverage: MasterCoverage.completeObserved,
                recordCount: rows.length, expectedTotal: total,
                pageCount: page, requestedPageSize: initial,
                effectivePageSize: effective, evidence: evidence,
                observedFrom: from, observedThrough: through,
              ),
              rows: rows,
            ));
            break;
          }
        }
        if (observations.length != kind.index + 1) {
          throw const _StageAbort(InvalidOperationFailure());
        }
      }
      final bundle = MasterBundle(identity: identity, datasets: observations);
      _guard(identity, signal);
      return Result.ok(bundle);
    } on _StageAbort catch (abort) {
      return Result.error(abort.failure);
    } on ArgumentError {
      if (!_current(identity)) {
        signal._cancel();
        return const Result.error(CancelledFailure());
      }
      return const Result.error(InvalidResponseFailure());
    } on Object {
      if (!_current(identity)) {
        signal._cancel();
        return const Result.error(CancelledFailure());
      }
      // Programming errors in current fake adapters remain observable.
      rethrow;
    } finally {
      _pending = null;
    }
  }
}
