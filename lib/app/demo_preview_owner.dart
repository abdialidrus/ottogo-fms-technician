import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../core/domain/failure/failure.dart';
import '../core/domain/result/result.dart';
import '../data/sqlite_work_repository.dart';
import '../domain/fuel_calibration.dart';
import '../features/fuel_calibration/domain/demo_fuel_draft_store.dart';
import '../features/inventory/domain/usecases/load_demo_inventory.dart';
import '../features/inventory/data/repositories/legacy_demo_inventory_reader.dart';
import '../features/inventory/presentation/cubit/inventory_cubit.dart';
import '../features/work_sessions/data/legacy_demo_work_repository.dart';
import '../features/work_sessions/domain/demo_work_usecases.dart';
import '../features/work_sessions/presentation/bloc/demo_work_bloc.dart';

/// One explicit synthetic launch owns its database, work/inventory state and
/// the shared fuel draft port. Not a session, native process shutdown hook or
/// operational owner. No replacement preview is launched from this widget.
final class DemoPreviewOwner {
  DemoPreviewOwner(this._repository) : _fuel = _DrainingFuelStore(_repository.demoFuelDrafts) {
    final workRepository = LegacyDemoWorkRepository(_repository,
      readSnapshot: _repository.readDemoSnapshot);
    work = DemoWorkBloc(load: LoadDemoWork(workRepository),
      save: SaveDemoWork(workRepository));
    inventory = InventoryCubit(
      LoadDemoInventory(LegacyDemoInventoryReader(_repository.inventory)),
    );
  }

  final SqliteWorkRepository _repository;
  final _DrainingFuelStore _fuel;
  DemoFuelDraftStore get fuel => _fuel;
  late final DemoWorkBloc work;
  late final InventoryCubit inventory;
  Future<void>? _closing;

  void start() {
    if (_closing != null) return;
    // A programming error is visible as a sanitized Flutter diagnostic;
    // normal typed failures are already represented by the state owners.
    unawaited(work.refresh().then<void>((_) {},
      onError: (Object _, StackTrace __) => _report('Initial work refresh failed.')));
    unawaited(inventory.refresh().then<void>((_) {},
      onError: (Object _, StackTrace __) => _report('Initial inventory refresh failed.')));
  }

  Future<void> close() => _closing ??= _drainAndClose();

  Future<void> _drainAndClose() async {
    // Each call immediately closes admission before its first await.
    // If an owner cannot close, retain the DB instead of racing a write.
    await Future.wait<void>([_fuel.close(), work.close(), inventory.closeAndDrain()]);
    await _repository.close();
  }

  static void _report(String message) => FlutterError.reportError(
    FlutterErrorDetails(exception: StateError(message),
      library: 'synthetic preview lifecycle'),
  );
}

/// Track admitted fuel reads/writes even when a route closes mid-operation.
/// Revoke new admission synchronously, drain actual completions, no retries.
final class _DrainingFuelStore implements DemoFuelDraftStore {
  _DrainingFuelStore(this._inner);
  final DemoFuelDraftStore _inner;
  final _pending = <Future<void>>{};
  bool _closed = false;
  Future<void>? _closing;

  Future<Result<T>> _run<T>(Future<Result<T>> Function() operation) {
    if (_closed) return Future.value(const Result.error(CancelledFailure()));
    final result = Future<Result<T>>.sync(operation);
    late final Future<void> drain;
    drain = result.then<void>((_) {}, onError: (Object _, StackTrace __) {})
      .whenComplete(() { _pending.remove(drain); });
    _pending.add(drain);
    return result;
  }

  @override
  Future<Result<FuelCalibrationDraft>> read(FuelCalibrationSnapshot original) =>
      _run(() => _inner.read(original));

  @override
  Future<Result<void>> save(FuelCalibrationDraft expected, FuelCalibrationDraft next) =>
      _run(() => _inner.save(expected, next));

  Future<void> close() {
    _closed = true;
    return _closing ??= Future.wait<void>(_pending.toList()).then<void>((_) {});
  }
}

final class DemoPreviewRoot extends StatefulWidget {
  const DemoPreviewRoot({required this.owner, required this.child, super.key});
  final DemoPreviewOwner owner;
  final Widget child;

  @override
  State<DemoPreviewRoot> createState() => _DemoPreviewRootState();
}

final class _DemoPreviewRootState extends State<DemoPreviewRoot> {
  @override
  void initState() {
    super.initState();
    widget.owner.start();
  }

  @override
  void dispose() {
    unawaited(widget.owner.close().then<void>((_) {},
      onError: (Object _, StackTrace __) =>
        DemoPreviewOwner._report('Preview resource teardown failed.')));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocProvider.value(
    value: widget.owner.work,
    child: BlocProvider.value(value: widget.owner.inventory, child: widget.child),
  );
}
