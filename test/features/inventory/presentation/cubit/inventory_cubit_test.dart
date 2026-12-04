import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/domain/usecase/usecase.dart';
import 'package:ottogo_fms_technician/domain/inventory.dart';
import 'package:ottogo_fms_technician/features/inventory/presentation/cubit/inventory_cubit.dart';

final class _ControlledLoad
    implements UseCase<List<InventoryEntry>, NoParams> {
  final calls = <Completer<Result<List<InventoryEntry>>>>[];

  @override
  Future<Result<List<InventoryEntry>>> call(NoParams params) {
    final call = Completer<Result<List<InventoryEntry>>>();
    calls.add(call);
    return call.future;
  }
}

final _entry = InventoryEntry(
  id: 'synthetic',
  kind: InventoryKind.device,
  identifier: 'DEMO-GPS-001',
  site: 'DEMO SITE',
  label: 'Synthetic',
  updatedAt: DateTime.utc(2026),
);

void main() {
  late _ControlledLoad load;
  late InventoryCubit cubit;

  setUp(() {
    load = _ControlledLoad();
    cubit = InventoryCubit(load);
    addTearDown(() async {
      await cubit.close();
      for (final call in load.calls) {
        if (!call.isCompleted) {
          call.complete(const Result.error(CancelledFailure()));
        }
      }
    });
  });

  test('initial state is not selectable; successful snapshot is immutable',
      () async {
    expect(cubit.state.canSelect, isFalse);
    final future = cubit.refresh();
    expect(cubit.state.busy, isTrue);
    final source = [_entry];
    load.calls.single.complete(Result.ok(source));
    await future;
    source.clear();
    expect(cubit.state.entries, [_entry]);
    expect(() => cubit.state.entries.clear(), throwsUnsupportedError);
    expect(cubit.state.canSelect, isTrue);
  });

  test('duplicate refresh shares one future and one read', () async {
    final first = cubit.refresh();
    final second = cubit.refresh();
    expect(second, same(first));
    expect(load.calls, hasLength(1));
    load.calls.single.complete(const Result.ok([]));
    await Future.wait([first, second]);
    expect(cubit.state.loaded, isTrue);
    expect(cubit.state.canSelect, isTrue);
    expect(cubit.state.entries, isEmpty);
  });

  test('failed refresh retains display snapshot but disables selection',
      () async {
    final first = cubit.refresh();
    load.calls[0].complete(Result.ok([_entry]));
    await first;
    final second = cubit.refresh();
    expect(cubit.state.entries, [_entry]);
    expect(cubit.state.canSelect, isFalse);
    load.calls[1].complete(const Result.error(StorageFailure()));
    await second;
    expect(cubit.state.entries, [_entry]);
    expect(cubit.state.loaded, isTrue);
    expect(cubit.state.failure, const StorageFailure());
    expect(cubit.state.canSelect, isFalse);
  });

  test('retry after expected failure can publish a fresh snapshot', () async {
    final first = cubit.refresh();
    load.calls[0].complete(const Result.error(StorageFailure()));
    await first;
    expect(cubit.state.loaded, isFalse);
    expect(cubit.state.busy, isFalse);
    final second = cubit.refresh();
    expect(cubit.state.failure, isNull);
    load.calls[1].complete(Result.ok([_entry]));
    await second;
    expect(cubit.state.canSelect, isTrue);
  });

  test('closing suppresses late successful result and new reads', () async {
    final pending = cubit.refresh();
    final before = cubit.state;
    final close = cubit.close();
    expect(cubit.close(), same(close));
    await close;
    load.calls.single.complete(Result.ok([_entry]));
    await pending;
    expect(cubit.state, same(before));
    await cubit.refresh();
    expect(load.calls, hasLength(1));
  });

  test('unexpected programming error remains observable, no stale selection',
      () async {
    final first = cubit.refresh();
    load.calls[0].complete(Result.ok([_entry]));
    await first;
    final pending = cubit.refresh();
    final error = StateError('synthetic programming error');
    final assertion = expectLater(pending, throwsA(same(error)));
    load.calls[1].completeError(error);
    await assertion;
    expect(cubit.state.canSelect, isFalse);
    expect(cubit.state.busy, isFalse);
    expect(cubit.state.entries, isEmpty);
  });

  test('independent owners never share snapshots', () async {
    final otherLoad = _ControlledLoad();
    final other = InventoryCubit(otherLoad);
    addTearDown(() async {
      await other.close();
      for (final call in otherLoad.calls) {
        if (!call.isCompleted) {
          call.complete(const Result.error(CancelledFailure()));
        }
      }
    });
    final first = cubit.refresh();
    final second = other.refresh();
    load.calls.single.complete(Result.ok([_entry]));
    otherLoad.calls.single.complete(const Result.ok([]));
    await Future.wait([first, second]);
    expect(cubit.state.entries, [_entry]);
    expect(other.state.entries, isEmpty);
  });
}
