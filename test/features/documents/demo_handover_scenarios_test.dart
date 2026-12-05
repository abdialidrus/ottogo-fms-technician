import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/features/documents/data/fake_document_repository.dart';
import 'package:ottogo_fms_technician/features/documents/data/synthetic_pdf_repository.dart';
import 'package:ottogo_fms_technician/features/documents/domain/demo_handover.dart';
import 'package:ottogo_fms_technician/features/documents/domain/demo_handover_scenarios.dart';
import 'package:ottogo_fms_technician/features/documents/domain/demo_pdf.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_models.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_usecases.dart';
import 'package:ottogo_fms_technician/features/documents/presentation/cubit/demo_handover_cubit.dart';

Future<BastDetail> readSample(
  FakeDocumentRepository repo, [
  String id = 'DEMO-BAST-002',
]) async =>
    (await GetBastDetail(repo)(id) as Ok<BastDetail>).value;

DemoFinalizationIntent reviewedIntent(BastDetail detail) {
  var draft = DemoHandoverDraft.start(detail);
  for (final slot in draft.bast.signers) {
    if (draft.mayCapture(slot)) {
      draft = (draft.capture(
        slot,
        DemoStrokeSample([[(10, 10), (100, 100)]]),
      ) as Ok<DemoHandoverDraft>).value;
    }
  }
  draft = (draft.acknowledge(
    installation: true,
    handover: true,
    note: false,
  ) as Ok<DemoHandoverDraft>).value;
  var elapsed = Duration.zero;
  final gate = DemoReviewGate(() => elapsed);
  expect(gate.begin(draft), isTrue);
  elapsed = DemoReviewGate.minimum;
  return (gate.confirm(draft) as Ok<DemoFinalizationIntent>).value;
}

BastDetail alternate(
  BastDetail original, {
  required String revision,
  BastStatus status = BastStatus.draft,
  bool handedOver = false,
  bool pairLocked = false,
}) {
  final b = original.bast;
  return BastDetail(
    bast: BastSnapshot(
      id: b.id,
      number: b.number,
      revision: revision,
      client: b.client,
      site: b.site,
      service: b.service,
      status: status,
      handedOver: handedOver,
      pairLocked: pairLocked,
      vehicles: b.vehicles,
      signers: b.signers,
    ),
    technicalFap: original.technicalFap,
  );
}

void main() {
  test('new revision retains old capture but refuses reuse in a new editor',
      () async {
    final original = await readSample(FakeDocumentRepository());
    final intent = reviewedIntent(original);
    final fresh = alternate(original, revision: 'demo-r2');
    expect(inspectDemoHandover(intent, Result.ok(fresh)),
        DemoHandoverObservation.changedRevision);
    final cubit = DemoHandoverCubit(fresh);
    addTearDown(cubit.close);
    expect(cubit.accept(intent), isFalse);
    expect(cubit.state.draft.captures, isEmpty);
    expect(cubit.state.draft.handover, isFalse);
    expect(intent.reviewed.captures.values.single.revision, 'demo-r1');
    expect(intent.reviewed.handover, isTrue);
  });

  test('reopened FINAL requires fresh review without carrying local captures', () async {
    final repo = FakeDocumentRepository();
    final finalDetail = await readSample(repo, 'DEMO-BAST-006');
    expect(DemoHandoverDraft.start(finalDetail).editable, isFalse);
    final reopened = alternate(finalDetail, revision: 'demo-reopened-r2');
    final draft = DemoHandoverDraft.start(reopened);
    expect(draft.editable, isTrue);
    // Existing recorded observations remain read-only; they are not local
    // captures and do not authorize handover or reuse of an old intent.
    expect(draft.captures, isEmpty);
    expect(draft.handover, isFalse);
    expect(draft.blockers, contains(DemoHandoverBlock.missingHandover));
    expect(DemoReviewGate(() => Duration.zero).begin(draft), isFalse);
    expect((await readSample(repo, 'DEMO-BAST-006')).bast.status,
        BastStatus.finalDocument);
  });

  test('unknown outcome stays unresolved after unchanged read or failure',
      () async {
    final repo = FakeDocumentRepository();
    final original = await readSample(repo);
    final intent = reviewedIntent(original);
    final unknown = DemoUnknownOutcome(intent);
    expect(unknown.observe(await GetBastDetail(repo)(original.bast.id)),
        DemoHandoverObservation.unchangedRevision);
    expect(unknown.observe(const Result.error(NetworkFailure())),
        DemoHandoverObservation.unavailable);
    expect(unknown.observe(const Result.error(NotFoundFailure())),
        DemoHandoverObservation.unavailable);
    expect(unknown.intent, same(intent));
    expect(intent.reviewed.bast.status, BastStatus.draft);
    expect(intent.reviewed.captures, isNotEmpty);
  });

  test('unknown outcome distinguishes revision and read-only observations',
      () async {
    final original = await readSample(FakeDocumentRepository());
    final unknown = DemoUnknownOutcome(reviewedIntent(original));
    final changed = alternate(original, revision: 'demo-r2');
    final locked = alternate(original, revision: original.bast.revision,
        pairLocked: true);
    final finalRead = alternate(original, revision: original.bast.revision,
        status: BastStatus.finalDocument, handedOver: true);
    expect(unknown.observe(Result.ok(changed)),
        DemoHandoverObservation.changedRevision);
    expect(unknown.observe(Result.ok(locked)),
        DemoHandoverObservation.readOnly);
    expect(unknown.observe(Result.ok(finalRead)),
        DemoHandoverObservation.readOnly);
    expect(unknown.intent.reviewed.bast.status, BastStatus.draft);
  });

  test('cross-document and changed or unavailable parent cannot match',
      () async {
    final original = await readSample(FakeDocumentRepository());
    final unknown = DemoUnknownOutcome(reviewedIntent(original));
    final other = await readSample(FakeDocumentRepository(), 'DEMO-BAST-001');
    final restricted = FakeDocumentRepository(
      allowedBastIds: ['DEMO-BAST-002'],
    );
    final denied = FakeDocumentRepository(allowedFapIds: []);
    expect(unknown.observe(Result.ok(other)),
        DemoHandoverObservation.differentDocument);
    expect(unknown.observe(await GetBastDetail(restricted)(original.bast.id)),
        DemoHandoverObservation.changedParent);
    expect(unknown.observe(await GetBastDetail(denied)(original.bast.id)),
        DemoHandoverObservation.changedParent);
  });

  test('local strokes and intent do not change sample PDF source identity',
      () async {
    final repo = FakeDocumentRepository();
    final original = await readSample(repo);
    final intent = reviewedIntent(original);
    final loader = SyntheticPdfRepository(GetBastDetail(repo));
    final fresh = await readSample(repo);
    final pdf = (await loader.load(DemoPdfRequest(
      detail: fresh,
      kind: DemoPdfKind.bast,
    )) as Ok<DemoPdf>).value;
    expect(pdf.number, original.bast.number);
    expect(pdf.revision, original.bast.revision);
    expect(fresh.bast.status, BastStatus.draft);
    expect(fresh.bast.handedOver, isFalse);
    expect(fresh.bast.signers.first.observation, SignerObservation.missing);
    expect(intent.reviewed.signed(original.bast.signers.first), isTrue);
    expect(pdf.copyBytes().take(5), orderedEquals([37, 80, 68, 70, 45]));
  });
}
