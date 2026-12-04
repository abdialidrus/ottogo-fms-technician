import 'dart:async';

import 'package:bloc/bloc.dart';

import '../../../../core/domain/failure/failure.dart';
import '../../../../core/domain/result/result.dart';
import '../../../../core/domain/usecase/usecase.dart';
import '../../../../domain/fuel_calibration.dart';
import '../../domain/fuel_draft_usecases.dart';
import '../../domain/fuel_read_repository.dart';

final class FuelDraftState {
  const FuelDraftState({
    required this.draft, this.busy = false, this.failure, this.review,
    this.scopeCurrent = true,
  });
  final FuelCalibrationDraft draft;
  final bool busy;
  final Failure? failure;
  final FuelDraftReview? review;
  final bool scopeCurrent;
}

/// One in-memory draft owner. Scope changes require owner teardown; this
/// class never persists, rebases or dispatches an edit.
final class FuelDraftCubit extends Cubit<FuelDraftState> {
  FuelDraftCubit({
    required FuelCalibrationDraft initial,
    required UseCase<FuelCalibrationSnapshot, FuelSelection> load,
    required bool Function() isScopeCurrent,
  }) : _load = load, _current = isScopeCurrent,
       super(FuelDraftState(draft: initial, scopeCurrent: isScopeCurrent()));

  final UseCase<FuelCalibrationSnapshot, FuelSelection> _load;
  final bool Function() _current;
  bool _active = false;
  bool _closing = false;
  Future<void>? _closeFuture;

  void _publishScopeLoss() {
    if (!_closing && !isClosed) {
      emit(FuelDraftState(draft: state.draft, scopeCurrent: false,
        failure: const AuthorizationFailure()));
    }
  }

  bool _admit(FuelCalibrationDraft expected) {
    if (_closing || isClosed) return false;
    if (!_current()) {
      _publishScopeLoss();
      return false;
    }
    if (!state.scopeCurrent || _active || !identical(expected, state.draft)) {
      return false;
    }
    _active = true;
    return true;
  }

  /// The expected draft reference is captured when a dialog opens. A late
  /// dialog result cannot overwrite a more recent local edit.
  Future<Result<void>> change(FuelCalibrationDraft expected, FuelDraftChange change) async {
    if (!_admit(expected)) return const Result.error(InvalidOperationFailure());
    emit(FuelDraftState(draft: expected, busy: true));
    try {
      final result = await const ChangeFuelDraft()(
        ChangeFuelDraftParams(draft: expected, change: change));
      if (_closing || isClosed) return const Result.error(CancelledFailure());
      if (!_current()) {
        _publishScopeLoss();
        return const Result.error(AuthorizationFailure());
      }
      switch (result) {
        case Ok<FuelCalibrationDraft>(:final value):
          emit(FuelDraftState(draft: value));
          return const Result.ok(null);
        case Err<FuelCalibrationDraft>(:final failure):
          emit(FuelDraftState(draft: expected, failure: failure));
          return Result.error(failure);
      }
    } on Object {
      if (!_closing && !isClosed) {
        emit(FuelDraftState(draft: expected, failure: const UnexpectedFailure(),
          scopeCurrent: _current()));
      }
      rethrow;
    } finally {
      _active = false;
    }
  }

  /// Review against a separately observed snapshot. Never replace original.
  Future<Result<FuelDraftReview>> review() async {
    final expected = state.draft;
    if (!_admit(expected)) return const Result.error(InvalidOperationFailure());
    emit(FuelDraftState(draft: expected, busy: true));
    try {
      final original = expected.original.calibration;
      final result = await _load(FuelSelection(vehicleId: original.vehicleId,
        calibrationId: original.id));
      if (_closing || isClosed) return const Result.error(CancelledFailure());
      if (!_current() || !state.scopeCurrent) {
        _publishScopeLoss();
        return const Result.error(AuthorizationFailure());
      }
      switch (result) {
        case Ok<FuelCalibrationSnapshot>(:final value):
          final review = reviewFuelDraft(expected, value);
          emit(FuelDraftState(draft: expected, review: review,
            scopeCurrent: review != FuelDraftReview.scopeMismatch));
          return Result.ok(review);
        case Err<FuelCalibrationSnapshot>(:final failure):
          emit(FuelDraftState(draft: expected, failure: failure,
            scopeCurrent: failure is! AuthorizationFailure &&
              failure is! AuthenticationFailure && failure is! SecurityFailure));
          return Result.error(failure);
      }
    } on Object {
      if (!_closing && !isClosed) {
        emit(FuelDraftState(draft: expected, failure: const UnexpectedFailure(),
          scopeCurrent: _current()));
      }
      rethrow;
    } finally {
      _active = false;
    }
  }

  @override
  Future<void> close() {
    final previous = _closeFuture;
    if (previous != null) return previous;
    _closing = true;
    return _closeFuture = super.close();
  }
}
