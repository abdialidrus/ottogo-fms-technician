import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:bloc_concurrency/bloc_concurrency.dart';

import '../../../../core/domain/failure/failure.dart';
import '../../../../core/domain/result/result.dart';
import '../../../../core/domain/usecase/usecase.dart';
import '../../../../domain/work_session.dart';
import '../../domain/demo_work_repository.dart';
import 'demo_work_state.dart';

sealed class DemoWorkEvent {
  const DemoWorkEvent._();
}

final class _Refresh extends DemoWorkEvent {
  const _Refresh(this.completion) : super._();
  final Completer<Result<void>> completion;
}

final class _Save extends DemoWorkEvent {
  const _Save(this.params, this.completion) : super._();
  final SaveDemoWorkParams params;
  final Completer<Result<LocalWorkReceipt>> completion;
}

/// Single serialized bucket for both refresh and writes, with synchronous
/// admission before add(). No queued stale editor snapshots and no second
/// concurrent write. This is a local guard, not backend idempotency.
final class DemoWorkBloc extends Bloc<DemoWorkEvent, DemoWorkState> {
  DemoWorkBloc({
    required UseCase<DemoWorkSnapshot, NoParams> load,
    required UseCase<LocalWorkReceipt, SaveDemoWorkParams> save,
  }) : _load = load, _save = save, super(const DemoWorkState.initial()) {
    on<DemoWorkEvent>(_handle, transformer: sequential());
  }

  final UseCase<DemoWorkSnapshot, NoParams> _load;
  final UseCase<LocalWorkReceipt, SaveDemoWorkParams> _save;
  Future<void>? _active;
  Future<Result<void>>? _refresh;
  Future<void>? _closeFuture;
  bool _closing = false;

  Future<Result<void>> refresh() {
    if (_closing || isClosed) {
      return Future.value(const Result.error(CancelledFailure()));
    }
    final current = _refresh;
    if (current != null) return current;
    if (_active != null) {
      return Future.value(const Result.error(InvalidOperationFailure()));
    }
    final completion = Completer<Result<void>>();
    _refresh = completion.future;
    _reserve(completion.future);
    add(_Refresh(completion));
    return completion.future;
  }

  Future<Result<LocalWorkReceipt>> save(
    WorkSession session, {required bool complete}
  ) {
    if (_closing || isClosed) {
      return Future.value(const Result.error(CancelledFailure()));
    }
    if (_active != null) {
      return Future.value(const Result.error(InvalidOperationFailure()));
    }
    final completion = Completer<Result<LocalWorkReceipt>>();
    _reserve(completion.future);
    add(_Save(
      SaveDemoWorkParams(session: session, complete: complete),
      completion,
    ));
    return completion.future;
  }

  void _reserve<T>(Future<Result<T>> future) {
    // Drain completion for shutdown without stealing the caller's error.
    _active = future.then<void>((_) {}, onError: (Object _, StackTrace __) {});
  }

  void _release() {
    _active = null;
    _refresh = null;
  }

  Future<void> _handle(DemoWorkEvent event, Emitter<DemoWorkState> emit) async {
    emit(state.started());
    switch (event) {
      case _Refresh(:final completion):
        try {
          final result = await _reload(emit);
          _release();
          completion.complete(result);
        } on Object catch (error, stack) {
          emit(state.failed(const UnexpectedFailure(), invalidateSnapshot: true));
          _release();
          completion.completeError(error, stack);
        }
      case _Save(:final params, :final completion):
        LocalWorkReceipt? committed;
        try {
          final result = await _save(params);
          switch (result) {
            case Err<LocalWorkReceipt>(:final failure):
              emit(state.failed(failure, invalidateSnapshot: true));
              _release();
              completion.complete(Result.error(failure));
            case Ok<LocalWorkReceipt>(:final value):
              committed = value;
              final reload = await _reload(emit, afterCommit: true);
              final receipt = switch (reload) {
                Ok<void>() => value,
                Err<void>(:final failure) => value.withRefreshFailure(failure),
              };
              _release();
              completion.complete(Result.ok(receipt));
          }
        } on Object catch (error, stack) {
          final receipt = committed;
          emit(state.failed(const UnexpectedFailure(),
            invalidateSnapshot: true, afterCommit: receipt != null));
          _release();
          if (receipt != null) {
            // Preserve a known commit even if the read projection has a bug.
            // Report through Bloc's error boundary with safe metadata only.
            completion.complete(Result.ok(
              receipt.withRefreshFailure(const UnexpectedFailure()),
            ));
            addError(StateError('Local projection refresh failed after commit.'));
          } else {
            completion.completeError(error, stack);
          }
        }
    }
  }

  Future<Result<void>> _reload(
    Emitter<DemoWorkState> emit, {bool afterCommit = false}
  ) async {
    final result = await _load(const NoParams());
    switch (result) {
      case Ok<DemoWorkSnapshot>(:final value):
        emit(state.refreshed(value));
        return const Result.ok(null);
      case Err<DemoWorkSnapshot>(:final failure):
        emit(state.failed(failure, invalidateSnapshot: true,
          afterCommit: afterCommit));
        return Result.error(failure);
    }
  }

  /// Drain the admitted local transaction and its receipt before closing.
  /// Never cancel a durable write or silently drop an accepted event.
  @override
  Future<void> close() {
    final previous = _closeFuture;
    if (previous != null) return previous;
    _closing = true;
    return _closeFuture = _drainAndClose();
  }

  Future<void> _drainAndClose() async {
    await _active;
    await super.close();
  }
}
