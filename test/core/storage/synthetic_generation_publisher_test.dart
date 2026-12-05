import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/storage/data/candidate_schema_database.dart';
import 'package:ottogo_fms_technician/core/storage/data/synthetic_generation_publisher.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';

WorkspaceIdentity scope({String group = 'group-a', String epoch = 'epoch-a'}) =>
    WorkspaceIdentity(
      owner: CandidateSchemaDatabase.fixtureBinding.owner,
      organizationId: 'org-a', groupId: group, epoch: epoch,
    );

FixtureGeneration generation(String id) => FixtureGeneration(
  id: id, coverage: FixtureCoverage.partial, count: 2, observedAtMs: 0,
);

Future<void> partition(CandidateSchemaDatabase db, WorkspaceIdentity scope) =>
    db.customStatement('INSERT INTO workspace_partitions VALUES (?, ?, ?, ?)', [
      CandidateSchemaDatabase.fixtureBinding.storeId.value,
      scope.organizationId, scope.groupId, scope.epoch,
    ]);

Future<List<String>> generations(CandidateSchemaDatabase db) async =>
    (await db.customSelect('SELECT generation_id FROM dataset_generations '
        'ORDER BY generation_id').get()).map((r) => r.read<String>('generation_id')).toList();

Future<List<String>> pointers(CandidateSchemaDatabase db) async =>
    (await db.customSelect('SELECT generation_id FROM active_dataset_generations '
        'ORDER BY generation_id').get()).map((r) => r.read<String>('generation_id')).toList();

void main() {
  late CandidateSchemaDatabase db;
  setUp(() => db = CandidateSchemaDatabase.syntheticMemory());
  tearDown(() => db.close());

  test('atomic metadata publication preserves the previous generation', () async {
    await partition(db, scope());
    final publisher = SyntheticGenerationPublisher(db);
    final ticket = publisher.activate(scope())!;
    expect(await publisher.publish(ticket, generation('g1'), expectedPrevious: null),
        FixturePublicationOutcome.committedCurrent);
    expect(await publisher.publish(ticket, generation('g2'), expectedPrevious: 'g1'),
        FixturePublicationOutcome.committedCurrent);
    expect(await generations(db), ['g1', 'g2']);
    expect(await pointers(db), ['g2']);
    expect(publisher.mayExpose(ticket), isTrue);
  });

  test('stale expected pointer blocks and preserves committed metadata', () async {
    await partition(db, scope());
    final publisher = SyntheticGenerationPublisher(db);
    final ticket = publisher.activate(scope())!;
    await publisher.publish(ticket, generation('g1'), expectedPrevious: null);
    expect(await publisher.publish(ticket, generation('g2'), expectedPrevious: null),
        FixturePublicationOutcome.requiresReview);
    expect(await generations(db), ['g1']);
    expect(await pointers(db), ['g1']);
    expect(publisher.reviewRequired, isTrue);
    expect(publisher.activate(scope()), isNull);
    expect(publisher.mayExpose(ticket), isFalse);
  });

  test('revocation before pointer update rolls back staged generation', () async {
    await partition(db, scope());
    var revoke = false;
    late SyntheticGenerationPublisher publisher;
    publisher = SyntheticGenerationPublisher(db, beforePointerForTest: () async {
      if (revoke) publisher.invalidate();
    });
    final ticket = publisher.activate(scope())!;
    await publisher.publish(ticket, generation('g1'), expectedPrevious: null);
    revoke = true;
    expect(await publisher.publish(ticket, generation('g2'), expectedPrevious: 'g1'),
        FixturePublicationOutcome.requiresReview);
    expect(await generations(db), ['g1']);
    expect(await pointers(db), ['g1']);
    expect(publisher.mayExpose(ticket), isFalse);
  });

  test('revocation after commit hides result without destructive rollback', () async {
    await partition(db, scope());
    late SyntheticGenerationPublisher publisher;
    publisher = SyntheticGenerationPublisher(db,
        afterCommitForTest: () async => publisher.invalidate());
    final ticket = publisher.activate(scope())!;
    expect(await publisher.publish(ticket, generation('g1'), expectedPrevious: null),
        FixturePublicationOutcome.committedHidden);
    expect(await generations(db), ['g1']);
    expect(await pointers(db), ['g1']);
    expect(publisher.mayExpose(ticket), isFalse);
  });

  test('concurrent publication and new scope activation blocked during write', () async {
    await partition(db, scope());
    final entered = Completer<void>();
    final release = Completer<void>();
    final publisher = SyntheticGenerationPublisher(db, beforePointerForTest: () async {
      entered.complete();
      await release.future;
    });
    final ticket = publisher.activate(scope())!;
    final pending = publisher.publish(ticket, generation('g1'), expectedPrevious: null);
    await entered.future;
    try {
      expect(await publisher.publish(ticket, generation('g2'), expectedPrevious: null),
          FixturePublicationOutcome.busy);
      expect(publisher.activate(scope(group: 'group-b')), isNull);
      publisher.invalidate();
      expect(publisher.mayExpose(ticket), isFalse);
    } finally {
      release.complete();
    }
    expect(await pending, FixturePublicationOutcome.requiresReview);
    expect(await generations(db), isEmpty);
    expect(await pointers(db), isEmpty);
  });

  test('scope reentry and foreign publisher ticket are denied', () async {
    await partition(db, scope());
    final publisher = SyntheticGenerationPublisher(db);
    final old = publisher.activate(scope())!;
    publisher.invalidate();
    final fresh = publisher.activate(scope())!;
    expect(await publisher.publish(old, generation('g1'), expectedPrevious: null),
        FixturePublicationOutcome.denied);
    // A second publisher is not used to write this DB; only a foreign ticket.
    final foreign = SyntheticGenerationPublisher(db).activate(scope())!;
    expect(await publisher.publish(foreign, generation('g1'), expectedPrevious: null),
        FixturePublicationOutcome.denied);
    expect(publisher.mayExpose(fresh), isTrue);
    expect(await generations(db), isEmpty);
  });

  test('same generation labels in independent scopes do not collide', () async {
    final a = scope();
    final b = scope(epoch: 'epoch-b');
    await partition(db, a);
    await partition(db, b);
    final publisher = SyntheticGenerationPublisher(db);
    final first = publisher.activate(a)!;
    await publisher.publish(first, generation('g1'), expectedPrevious: null);
    final second = publisher.activate(b)!;
    await publisher.publish(second, generation('g1'), expectedPrevious: null);
    expect(await pointers(db), ['g1', 'g1']);
    expect(publisher.mayExpose(first), isFalse);
    expect(publisher.mayExpose(second), isTrue);
  });

  test('post-commit observation failure is ambiguous, not safe retry', () async {
    await partition(db, scope());
    final publisher = SyntheticGenerationPublisher(db,
        afterCommitForTest: () async => throw StateError('synthetic'));
    final ticket = publisher.activate(scope())!;
    expect(await publisher.publish(ticket, generation('g1'), expectedPrevious: null),
        FixturePublicationOutcome.requiresReview);
    expect(await pointers(db), ['g1']);
    expect(await publisher.publish(ticket, generation('g2'), expectedPrevious: 'g1'),
        FixturePublicationOutcome.denied);
    expect(publisher.mayExpose(ticket), isFalse);
  });
}
