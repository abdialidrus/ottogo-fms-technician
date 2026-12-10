import 'dart:async';

import 'package:bloc/bloc.dart';

import '../../../../core/domain/result/result.dart';
import '../../../../core/domain/usecase/usecase.dart';
import '../../../../domain/inventory.dart';
import 'inventory_state.dart';

/// One owner of synthetic inventory state. The local read has no cancellation
/// primitive; overlapping refresh calls join one future. Closing the owner
/// immediately invalidates late results, without claiming to cancel SQLite.
final class InventoryCubit extends Cubit<InventoryState> {
  InventoryCubit(UseCase<List<InventoryEntry>, NoParams> load)
    : _load = load,
      super(const InventoryState.initial());

  final UseCase<List<InventoryEntry>, NoParams> _load;
  Future<void>? _inFlight;
  Future<void>? _closeFuture;
  bool _closing = false;

  Future<void> refresh() {
    if (_closing || isClosed) {
      return Future<void>.value();
    }
    final existing = _inFlight;
    if (existing != null) {
      return existing;
    }
    final completion = Completer<void>();
    // Reserve the operation before emitting so reentrant refresh joins it.
    _inFlight = completion.future;
    unawaited(
      _performRefresh().then<void>(
        (_) {
          _inFlight = null;
          completion.complete();
        },
        onError: (Object error, StackTrace stackTrace) {
          _inFlight = null;
          completion.completeError(error, stackTrace);
        },
      ),
    );
    return completion.future;
  }

  Future<void> _performRefresh() async {
    emit(state.refreshing());
    try {
      final result = await _load(const NoParams());
      if (_closing || isClosed) {
        return;
      }
      switch (result) {
        case Ok<List<InventoryEntry>>(:final value):
          emit(state.succeeded(value));
        case Err<List<InventoryEntry>>(:final failure):
          emit(state.failed(failure));
      }
    } on Object {
      // Programming errors remain observable through the returned future.
      // Clear any previously selectable snapshot rather than treating it
      // as a successful refresh or swallowing the error.
      if (!_closing && !isClosed) {
        emit(const InventoryState.initial());
      }
      rethrow;
    }
  }

  /// The demo root must drain the actual read before closing its shared DB.
  /// Keep ordinary close() semantics for route/test owners.
  Future<void> closeAndDrain() async {
    final pending = _inFlight;
    final drain = pending?.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    await close();
    await drain;
  }

  @override
  Future<void> close() {
    final previous = _closeFuture;
    if (previous != null) {
      return previous;
    }
    _closing = true;
    return _closeFuture = super.close();
  }
}
