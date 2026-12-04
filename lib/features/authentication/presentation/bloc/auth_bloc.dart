import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:bloc_concurrency/bloc_concurrency.dart';

import '../../../../core/domain/failure/failure.dart';
import '../../../../core/domain/result/result.dart';
import '../../../../core/domain/usecase/usecase.dart';
import '../../../../domain/auth.dart';
import '../../domain/auth_repository.dart';
import '../../domain/auth_usecases.dart';
import 'auth_state.dart';

sealed class AuthEvent {
  const AuthEvent._();
}

final class _Intent extends AuthEvent {
  const _Intent(this.action, this.completion, {this.credentials}) : super._();

  final AuthAction action;
  final Completer<Result<void>> completion;
  final LoginParams? credentials;

  @override
  String toString() => 'AuthIntent(${action.name})';
}

/// Single admission gate and event bucket for the online-only session.
/// Logout remains available during cooldown. No automatic retry or restore.
final class AuthBloc extends Bloc<AuthEvent, AuthState> {
  AuthBloc({
    required AuthRepository repository,
    Duration Function()? elapsed,
  }) : _repository = repository,
       _initialize = InitializeAuth(repository),
       _login = Login(repository),
       _getProfile = GetProfile(repository),
       _logout = Logout(repository),
       _elapsed = elapsed ?? _monotonicClock(),
       super(const AuthState()) {
    on<AuthEvent>(_handle, transformer: sequential());
  }

  final AuthRepository _repository;
  final InitializeAuth _initialize;
  final Login _login;
  final GetProfile _getProfile;
  final Logout _logout;
  final Duration Function() _elapsed;
  Future<void>? _active;
  Future<void>? _closeFuture;
  bool _closing = false;

  static Duration Function() _monotonicClock() {
    final clock = Stopwatch()..start();
    return () => clock.elapsed;
  }

  int get remainingSeconds {
    final deadline = state.retryDeadline;
    if (deadline == null) return 0;
    final remaining = deadline - _elapsed();
    return remaining <= Duration.zero
        ? 0
        : (remaining.inMicroseconds + 999999) ~/ 1000000;
  }

  bool get coolingDown => state.retryBlocked || remainingSeconds > 0;

  Future<Result<void>> initialize() => _submit(AuthAction.initialize);
  Future<Result<void>> login(LoginParams params) =>
      _submit(AuthAction.login, credentials: params);
  Future<Result<void>> refresh() => _submit(AuthAction.refresh);
  Future<Result<void>> logout() => _submit(AuthAction.logout);

  Future<Result<void>> _submit(AuthAction action, {LoginParams? credentials}) {
    if (_closing || isClosed) {
      return Future.value(const Result.error(CancelledFailure()));
    }
    final allowed = switch (action) {
      AuthAction.initialize => !state.ready && state.profile == null,
      AuthAction.login => state.ready && state.profile == null && !coolingDown,
      AuthAction.refresh => state.ready && state.profile != null && !coolingDown,
      AuthAction.logout => state.profile != null,
    };
    if (_active != null || !allowed) {
      return Future.value(const Result.error(InvalidOperationFailure()));
    }
    if (credentials != null &&
        (credentials.email.trim().isEmpty || credentials.password.isEmpty)) {
      return Future.value(Result.error(ValidationFailure({
        'credentials': ['required'],
      })));
    }
    final completion = Completer<Result<void>>();
    _active = completion.future.then<void>(
      (_) {}, onError: (Object _, StackTrace __) {},
    );
    add(_Intent(action, completion, credentials: credentials));
    return completion.future;
  }

  Future<Result<void>> _execute(_Intent intent) async {
    switch (intent.action) {
      case AuthAction.initialize:
        return _initialize(const NoParams());
      case AuthAction.login:
        return _asUnit(await _login(intent.credentials!));
      case AuthAction.refresh:
        return _asUnit(await _getProfile(const NoParams()));
      case AuthAction.logout:
        return _logout(const NoParams());
    }
  }

  Result<void> _asUnit(Result<AccountProfile> result) => switch (result) {
    Ok<AccountProfile>() => const Result.ok(null),
    Err<AccountProfile>(:final failure) => Result.error(failure),
  };

  Future<void> _handle(AuthEvent event, Emitter<AuthState> emit) async {
    final intent = event as _Intent;
    final previous = state;
    emit(AuthState(
      ready: previous.ready, busy: true,
      profile: intent.action == AuthAction.logout ? null : previous.profile,
      action: intent.action, stale: previous.stale,
      retryDeadline: previous.retryDeadline, retryBlocked: previous.retryBlocked,
    ));
    try {
      final result = await _execute(intent);
      final failure = switch (result) {
        Ok<void>() => null,
        Err<void>(:final failure) => failure,
      };
      var deadline = previous.retryDeadline;
      var blocked = previous.retryBlocked;
      if (failure is RateLimitFailure) {
        final delay = failure.retryAfter;
        if (delay == null) {
          blocked = true;
        } else {
          final next = _elapsed() + delay;
          if (deadline == null || next > deadline) deadline = next;
        }
      }
      final profile = intent.action == AuthAction.logout
          ? null : _repository.profile;
      final ready = failure is StorageFailure ||
          (intent.action == AuthAction.logout && failure != null)
          ? false
          : intent.action == AuthAction.initialize
              ? failure == null
              : previous.ready;
      if (!_closing) {
        emit(AuthState(
          ready: ready, profile: ready ? profile : null,
          failure: failure, action: intent.action,
          stale: profile != null && failure != null,
          retryDeadline: deadline, retryBlocked: blocked,
          loggedOut: intent.action == AuthAction.logout && failure == null,
        ));
      }
      _active = null;
      intent.completion.complete(result);
    } on Object catch (error, stack) {
      // Unexpected failure is not authentication success. Require local
      // reinitialization before another login; preserve the cooldown.
      if (!_closing) {
        emit(AuthState(
          failure: const UnexpectedFailure(), action: intent.action,
          retryDeadline: previous.retryDeadline, retryBlocked: previous.retryBlocked,
        ));
      }
      _active = null;
      intent.completion.completeError(error, stack);
    }
  }

  @override
  Future<void> close() {
    final previous = _closeFuture;
    if (previous != null) return previous;
    _closing = true;
    return _closeFuture = _drainAndClose();
  }

  Future<void> _drainAndClose() async {
    await _active;
    try {
      await _repository.close();
    } finally {
      await super.close();
    }
  }
}
