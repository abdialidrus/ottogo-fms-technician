import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/domain/usecase/usecase.dart';
import 'package:ottogo_fms_technician/domain/work_session.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/demo_work_repository.dart';
import 'package:ottogo_fms_technician/features/work_sessions/presentation/bloc/demo_work_bloc.dart';

final class _Load implements UseCase<DemoWorkSnapshot, NoParams> {
  int count = 0;
  Future<Result<DemoWorkSnapshot>> Function() read =
      () async => Result.ok(DemoWorkSnapshot(sessions: [], pending: []));

  @override
  Future<Result<DemoWorkSnapshot>> call(NoParams params) {
    count++;
    return read();
  }
}

final class _Save implements UseCase<LocalWorkReceipt, SaveDemoWorkParams> {
  int count = 0;
  Future<Result<LocalWorkReceipt>> Function(SaveDemoWorkParams) write =
      (params) async => Result.ok(LocalWorkReceipt(
        revision: params.session.revision + 1,
        completedLocally: params.complete,
      ));

  @override
  Future<Result<LocalWorkReceipt>> call(SaveDemoWorkParams params) {
    count++;
    return write(params);
  }
}

WorkSession draft({int revision = 0}) => WorkSession(
  id: 'synthetic-work',
  kind: WorkKind.installation,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  revision: revision,
);

void main() {
  late _Load load;
  late _Save save;
  late DemoWorkBloc bloc;
  setUp(() {
    load = _Load();
    save = _Save();
    bloc = DemoWorkBloc(load: load, save: save);
    addTearDown(bloc.close);
  });

  test('refresh requests share admission and immutable snapshot', () async {
    final source = [draft()];
    load.read = () async => Result.ok(DemoWorkSnapshot(sessions: source, pending: []));
    final first = bloc.refresh();
    final second = bloc.refresh();
    expect(second, same(first));
    await first;
    source.clear();
    expect(load.count, 1);
    expect(bloc.state.canOpen, isTrue);
    expect(bloc.state.sessions, hasLength(1));
    expect(() => bloc.state.sessions.clear(), throwsUnsupportedError);
  });

  test('save and refresh cannot overlap or queue stale writes', () async {
    final entered = Completer<void>();
    final gate = Completer<Result<LocalWorkReceipt>>();
    save.write = (_) { entered.complete(); return gate.future; };
    addTearDown(() {
      if (!gate.isCompleted) {
        gate.complete(const Result.error(CancelledFailure()));
      }
    });
    final first = bloc.save(draft(), complete: false);
    await entered.future;
    final duplicate = await bloc.save(draft(), complete: true);
    final refresh = await bloc.refresh();
    expect((duplicate as Err<LocalWorkReceipt>).failure, const InvalidOperationFailure());
    expect((refresh as Err<void>).failure, const InvalidOperationFailure());
    expect(save.count, 1);
    expect(load.count, 0);
    gate.complete(const Result.ok(LocalWorkReceipt(revision: 1, completedLocally: false)));
    expect((await first as Ok<LocalWorkReceipt>).value.revision, 1);
    expect(load.count, 1);
  });

  test('save is rejected while refresh is admitted', () async {
    final first = bloc.refresh();
    final rejected = await bloc.save(draft(), complete: false);
    expect((rejected as Err<LocalWorkReceipt>).failure, const InvalidOperationFailure());
    await first;
    expect(save.count, 0);
  });

  test('known commit survives failed projection refresh', () async {
    await bloc.refresh();
    load.read = () async => const Result.error(StorageFailure());
    final result = await bloc.save(draft(revision: 3), complete: true);
    final receipt = (result as Ok<LocalWorkReceipt>).value;
    expect(receipt.revision, 4);
    expect(receipt.completedLocally, isTrue);
    expect(receipt.refreshFailure, const StorageFailure());
    expect(bloc.state.committedRefreshFailed, isTrue);
    expect(bloc.state.canOpen, isFalse);
    expect(save.count, 1);
  });

  test('rejected write does not produce receipt or refresh', () async {
    save.write = (_) async => const Result.error(ConflictFailure());
    final result = await bloc.save(draft(), complete: false);
    expect((result as Err<LocalWorkReceipt>).failure, const ConflictFailure());
    expect(load.count, 0);
    expect(bloc.state.busy, isFalse);
    expect(bloc.state.canOpen, isFalse);
  });

  test('unexpected write error propagates and releases admission', () async {
    final error = StateError('synthetic');
    save.write = (_) async => throw error;
    await expectLater(bloc.save(draft(), complete: false), throwsA(same(error)));
    expect(bloc.state.busy, isFalse);
    expect(bloc.state.canOpen, isFalse);
    await bloc.refresh();
    expect(bloc.state.canOpen, isTrue);
  });

  test('close drains accepted save and prevents new admission', () async {
    final gate = Completer<Result<LocalWorkReceipt>>();
    save.write = (_) => gate.future;
    addTearDown(() {
      if (!gate.isCompleted) {
        gate.complete(const Result.error(CancelledFailure()));
      }
    });
    final pending = bloc.save(draft(), complete: false);
    final close = bloc.close();
    expect(bloc.close(), same(close));
    expect((await bloc.refresh() as Err<void>).failure, const CancelledFailure());
    expect((await bloc.save(draft(), complete: false) as Err<LocalWorkReceipt>).failure,
        const CancelledFailure());
    gate.complete(const Result.ok(LocalWorkReceipt(revision: 1, completedLocally: false)));
    expect(await pending, isA<Ok<LocalWorkReceipt>>());
    await close;
    expect(bloc.isClosed, isTrue);
    expect(save.count, 1);
  });
}
