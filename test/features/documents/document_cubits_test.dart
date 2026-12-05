import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/domain/usecase/usecase.dart';
import 'package:ottogo_fms_technician/features/documents/data/fake_document_repository.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_models.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_usecases.dart';
import 'package:ottogo_fms_technician/features/documents/presentation/cubit/document_list_cubit.dart';
import 'package:ottogo_fms_technician/features/documents/presentation/cubit/document_detail_cubit.dart';

final class ControlledList implements UseCase<List<BastSummary>, NoParams> {
  Completer<Result<List<BastSummary>>> gate = Completer();
  int calls = 0;
  @override
  Future<Result<List<BastSummary>>> call(NoParams params) {
    calls++;
    return gate.future;
  }
}

final class ControlledDetail implements UseCase<BastDetail, String> {
  final gate = Completer<Result<BastDetail>>();
  int calls = 0;
  @override
  Future<Result<BastDetail>> call(String id) {
    calls++;
    return gate.future;
  }
}

void main() {
  test('list filter and search select current visible identity only', () async {
    final cubit = DocumentListCubit(ListBast(FakeDocumentRepository()));
    addTearDown(cubit.close);
    await cubit.refresh();
    final first = cubit.state.visible.first;
    expect(cubit.mayOpen(first), isTrue);
    cubit.filter(category: BastCategory.review);
    expect(cubit.mayOpen(first), isFalse);
    expect(cubit.state.visible.single.id, 'DEMO-BAST-007');
    cubit.filter(query: 'missing');
    expect(cubit.state.visible, isEmpty);
  });

  test('overlapping refresh rejected, failure clears previous selectable rows', () async {
    final load = ControlledList();
    final cubit = DocumentListCubit(load);
    addTearDown(() async {
      if (!load.gate.isCompleted) load.gate.complete(const Result.error(CancelledFailure()));
      await cubit.close();
    });
    final rows = (await FakeDocumentRepository().listBast() as Ok<List<BastSummary>>).value;
    final first = cubit.refresh();
    await cubit.refresh();
    expect(load.calls, 1);
    load.gate.complete(Result.ok(rows));
    await first;
    expect(cubit.mayOpen(rows.first), isTrue);
    load.gate = Completer();
    final refresh = cubit.refresh();
    expect(cubit.mayOpen(rows.first), isFalse);
    load.gate.complete(const Result.error(NetworkFailure()));
    await refresh;
    expect(cubit.state.records, isEmpty);
    expect(cubit.state.failure, const NetworkFailure());
  });

  test('list late result after close cannot publish', () async {
    final load = ControlledList();
    final cubit = DocumentListCubit(load);
    addTearDown(() async {
      if (!load.gate.isCompleted) load.gate.complete(const Result.error(CancelledFailure()));
      if (!cubit.isClosed) await cubit.close();
    });
    final future = cubit.refresh();
    await cubit.close();
    load.gate.complete(const Result.ok([]));
    await future;
    expect(cubit.state.loaded, isFalse);
  });

  test('detail ignores duplicate refresh and late result after close', () async {
    final load = ControlledDetail();
    final cubit = DocumentDetailCubit(load, 'DEMO-BAST-001');
    addTearDown(() async {
      if (!load.gate.isCompleted) load.gate.complete(const Result.error(CancelledFailure()));
      if (!cubit.isClosed) await cubit.close();
    });
    final future = cubit.refresh();
    await cubit.refresh();
    expect(load.calls, 1);
    await cubit.close();
    load.gate.complete(const Result.error(NetworkFailure()));
    await future;
    expect(cubit.state.detail, isNull);
    expect(cubit.state.failure, isNull);
  });
}
