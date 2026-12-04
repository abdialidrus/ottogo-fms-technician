import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/domain/inventory.dart';
import 'package:ottogo_fms_technician/domain/work_repository.dart';
import 'package:ottogo_fms_technician/domain/work_session.dart';
import 'package:ottogo_fms_technician/features/work_sessions/data/legacy_demo_work_repository.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/demo_work_repository.dart';

final class _Repository implements WorkRepository {
  int drafts = 0;
  int completed = 0;
  Object? error;

  @override
  Future<List<WorkSession>> list() async => [];
  @override
  Future<List<PendingOperation>> pending() async => [];
  @override
  Future<void> saveDraft(WorkSession session) async {
    drafts++;
    final failure = error;
    if (failure != null) throw failure;
  }
  @override
  Future<void> complete(WorkSession session) async {
    completed++;
    final failure = error;
    if (failure != null) throw failure;
  }
}

WorkSession session({bool valid = true}) => WorkSession(
  id: 'synthetic-work', kind: WorkKind.installation,
  createdAt: DateTime.utc(2026), updatedAt: DateTime.utc(2026),
  unit: valid ? 'DEMO-UNIT' : '', device: 'DEMO-GPS', notes: 'Synthetic',
  revision: 2,
);

void main() {
  late _Repository source;
  late LegacyDemoWorkRepository repository;
  setUp(() {
    source = _Repository();
    repository = LegacyDemoWorkRepository(source);
  });

  test('draft receipt follows successful repository revision contract', () async {
    final result = await repository.save(SaveDemoWorkParams(session: session(), complete: false));
    final receipt = (result as Ok<LocalWorkReceipt>).value;
    expect(receipt.revision, 3);
    expect(receipt.completedLocally, isFalse);
    expect(source.drafts, 1);
    expect(source.completed, 0);
  });

  test('completion validation blocks invalid input before repository call', () async {
    final result = await repository.save(SaveDemoWorkParams(session: session(valid: false), complete: true));
    expect((result as Err<LocalWorkReceipt>).failure, isA<ValidationFailure>());
    expect(source.completed, 0);
    final good = await repository.save(SaveDemoWorkParams(session: session(), complete: true));
    expect((good as Ok<LocalWorkReceipt>).value.completedLocally, isTrue);
    expect(source.completed, 1);
  });

  test('revision and reference conflicts remain rejected', () async {
    source.error = const DraftRevisionConflict();
    final draft = await repository.save(SaveDemoWorkParams(session: session(), complete: false));
    expect((draft as Err<LocalWorkReceipt>).failure, const ConflictFailure());
    source.error = const StaleInventoryReference();
    final completed = await repository.save(SaveDemoWorkParams(session: session(), complete: true));
    expect((completed as Err<LocalWorkReceipt>).failure, const InvalidOperationFailure());
  });

  test('unexpected storage programming error remains observable', () async {
    final error = StateError('synthetic');
    source.error = error;
    await expectLater(repository.save(SaveDemoWorkParams(session: session(), complete: false)), throwsA(same(error)));
  });
}
