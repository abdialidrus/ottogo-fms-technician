import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/domain/usecase/usecase.dart';
import 'package:ottogo_fms_technician/features/documents/data/fake_document_repository.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_models.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_usecases.dart';

void main() {
  test('default scope and category counts distinguish incomplete final', () async {
    final rows = (await ListBast(FakeDocumentRepository())(const NoParams())
      as Ok<List<BastSummary>>).value;
    expect(rows.length, 7);
    expect(rows.where((r) => r.category == BastCategory.active).length, 5);
    expect(rows.where((r) => r.category == BastCategory.completed).length, 1);
    expect(rows.where((r) => r.category == BastCategory.review).length, 1);
    expect(rows.any((r) => r.id == 'DEMO-BAST-008'), isFalse);
    expect(() => rows.clear(), throwsUnsupportedError);
  });

  test('direct lookup outside scope and unknown ID expose no record', () async {
    final repo = FakeDocumentRepository();
    for (final id in ['DEMO-BAST-008', 'unknown']) {
      expect((await repo.readBast(id) as Err<BastSnapshot>).failure,
        const NotFoundFailure());
      expect((await repo.readRelatedTechnicalFap(id) as Err<TechnicalFap>).failure,
        const NotFoundFailure());
    }
  });

  test('BAST grant does not imply FAP access and FAP grant does not imply BAST', () async {
    final repo = FakeDocumentRepository(allowedBastIds: ['DEMO-BAST-001'], allowedFapIds: []);
    final detail = (await GetBastDetail(repo)('DEMO-BAST-001') as Ok<BastDetail>).value;
    expect(detail.technicalFap, isNull);
    final other = FakeDocumentRepository(allowedBastIds: [], allowedFapIds: ['DEMO-FAP-001']);
    expect(await GetBastDetail(other)('DEMO-BAST-001'), isA<Err<BastDetail>>());
    expect(await other.readRelatedTechnicalFap('DEMO-BAST-001'), isA<Err<TechnicalFap>>());
  });

  test('technical FAP omits unit rows from separately denied BASTs', () async {
    final repo = FakeDocumentRepository(allowedBastIds: ['DEMO-BAST-001'],
      allowedFapIds: ['DEMO-FAP-001']);
    final detail = (await GetBastDetail(repo)('DEMO-BAST-001') as Ok<BastDetail>).value;
    expect(detail.technicalFap!.unitLabels, ['DEMO-UNIT-1-1']);
    expect(detail.technicalFap!.unitLabels, isNot(contains('DEMO-UNIT-2-1')));
  });

  test('technical FAP shared by authorized BASTs with matching unit labels', () async {
    final usecase = GetBastDetail(FakeDocumentRepository());
    final first = (await usecase('DEMO-BAST-001') as Ok<BastDetail>).value;
    final second = (await usecase('DEMO-BAST-002') as Ok<BastDetail>).value;
    expect(first.technicalFap!.id, second.technicalFap!.id);
    expect(first.technicalFap!.unitLabels, contains(first.bast.vehicles.single.values[TechnicalField.unit]));
    expect(() => first.technicalFap!.unitLabels.clear(), throwsUnsupportedError);
  });

  test('multi-unit, additional signer, existing and missing technical fields', () async {
    final repo = FakeDocumentRepository();
    final two = (await repo.readBast('DEMO-BAST-002') as Ok<BastSnapshot>).value;
    final three = (await repo.readBast('DEMO-BAST-003') as Ok<BastSnapshot>).value;
    final four = (await repo.readBast('DEMO-BAST-004') as Ok<BastSnapshot>).value;
    expect(two.signers.singleWhere((s) => s.role == SignerRole.technician).observation,
      SignerObservation.recorded);
    expect(three.vehicles.length, 2);
    expect(three.signers.any((s) => s.role == SignerRole.additional && s.requiredForReview), isTrue);
    expect(four.vehicles.single.fillCandidates, {TechnicalField.engine, TechnicalField.meter});
    expect(four.vehicles.single.values[TechnicalField.engine], isNull);
    expect(() => four.vehicles.single.values.clear(), throwsUnsupportedError);
    expect(() => three.signers.clear(), throwsUnsupportedError);
  });

  test('FINAL read-only even without pair lock', () async {
    final repo = FakeDocumentRepository();
    for (final id in ['DEMO-BAST-006', 'DEMO-BAST-007']) {
      final doc = (await repo.readBast(id) as Ok<BastSnapshot>).value;
      expect(doc.readOnly, isTrue);
    }
    final partial = (await repo.readBast('DEMO-BAST-007') as Ok<BastSnapshot>).value;
    expect(partial.pairLocked, isFalse);
    expect(partial.summary.category, BastCategory.review);
  });

  test('simulated failure is typed and never replaced with successful dummy data', () async {
    final repo = FakeDocumentRepository(simulateReadFailure: true);
    expect((await ListBast(repo)(const NoParams()) as Err<List<BastSummary>>).failure, const NetworkFailure());
    expect((await GetBastDetail(repo)('DEMO-BAST-001') as Err<BastDetail>).failure, const NetworkFailure());
  });

  test('nonempty value cannot be a missing-field candidate', () {
    expect(() => BastVehicle(id:'DEMO-ROW',model:'DEMO',values:{
      for(final field in TechnicalField.values) field:'recorded',
    },fillCandidates:[TechnicalField.unit]), throwsArgumentError);
  });
}
