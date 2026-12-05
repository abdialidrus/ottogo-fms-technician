import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/features/documents/data/fake_document_repository.dart';
import 'package:ottogo_fms_technician/features/documents/data/synthetic_pdf_repository.dart';
import 'package:ottogo_fms_technician/features/documents/domain/demo_pdf.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_models.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_usecases.dart';
import 'package:ottogo_fms_technician/features/documents/presentation/cubit/demo_pdf_cubit.dart';

Future<BastDetail> detail(FakeDocumentRepository repo, [String id = 'DEMO-BAST-001']) async =>
  (await GetBastDetail(repo)(id) as Ok<BastDetail>).value;

class ControlledRepository implements DemoPdfRepository {
  final gate = Completer<Result<DemoPdf>>();
  int calls = 0;
  @override
  Future<Result<DemoPdf>> load(DemoPdfRequest request) {
    calls++;
    return gate.future;
  }
}

class FixedRenderer implements DemoPdfRenderer {
  @override
  Future<Result<DemoPdfPageImage>> render(DemoPdf pdf, int page) async =>
    Result.ok(DemoPdfPageImage(page: page, totalPages: 2, bytes: Uint8List.fromList([1])));
}

void main() {
  test('synthetic PDF generation produces bounded bytes with PDF header and correct identity', () async {
    final repo = FakeDocumentRepository();
    final selected = await detail(repo);
    final loader = SyntheticPdfRepository(GetBastDetail(repo));
    for (final kind in DemoPdfKind.values) {
      final result = await loader.load(DemoPdfRequest(detail: selected, kind: kind));
      final pdf = (result as Ok<DemoPdf>).value;
      expect(pdf.kind, kind);
      expect(pdf.number, kind == DemoPdfKind.bast ? selected.bast.number : selected.technicalFap!.number);
      expect(ascii.decode(pdf.copyBytes().take(5).toList()), '%PDF-');
      expect(pdf.byteCount, lessThanOrEqualTo(512 * 1024));
      final copy = pdf.copyBytes();
      copy[0] = 0;
      expect(pdf.copyBytes()[0], 37);
    }
  });

  test('unavailable FAP cannot produce a sample PDF', () async {
    final repo = FakeDocumentRepository();
    final selected = await detail(repo, 'DEMO-BAST-005');
    final result = await SyntheticPdfRepository(GetBastDetail(repo)).load(
      DemoPdfRequest(detail:selected, kind:DemoPdfKind.technicalFap));
    expect((result as Err<DemoPdf>).failure, const NotFoundFailure());
  });

  test('re-read denies previously selected BAST outside new grant', () async {
    final selected = await detail(FakeDocumentRepository());
    final restricted = FakeDocumentRepository(allowedBastIds: []);
    final result = await SyntheticPdfRepository(GetBastDetail(restricted)).load(
      DemoPdfRequest(detail:selected, kind:DemoPdfKind.bast));
    expect((result as Err<DemoPdf>).failure, const NotFoundFailure());
  });

  test('stale revision rejected before generation', () async {
    final repo = FakeDocumentRepository();
    final selected = await detail(repo);
    final b = selected.bast;
    final stale = BastDetail(bast:BastSnapshot(
      id:b.id, number:b.number, revision:'old-revision', client:b.client,
      site:b.site, service:b.service, status:b.status, handedOver:b.handedOver,
      pairLocked:b.pairLocked, vehicles:b.vehicles, signers:b.signers),
      technicalFap:selected.technicalFap);
    final result = await SyntheticPdfRepository(GetBastDetail(repo)).load(
      DemoPdfRequest(detail:stale, kind:DemoPdfKind.bast));
    expect((result as Err<DemoPdf>).failure, const ConflictFailure());
  });

  test('changed technical projection cannot reuse previously selected FAP', () async {
    final selected = await detail(FakeDocumentRepository());
    final restricted = FakeDocumentRepository(allowedBastIds:['DEMO-BAST-001']);
    final result = await SyntheticPdfRepository(GetBastDetail(restricted)).load(
      DemoPdfRequest(detail:selected, kind:DemoPdfKind.technicalFap));
    expect((result as Err<DemoPdf>).failure, const ConflictFailure());
  });

  test('memory cache owned by detail, single admission, explicit clear', () async {
    final selected = await detail(FakeDocumentRepository());
    final repo = ControlledRepository();
    final cubit = DemoPdfCubit(LoadDemoPdf(repo), selected);
    addTearDown(() async {
      if (!repo.gate.isCompleted) repo.gate.complete(const Result.error(CancelledFailure()));
      await cubit.close();
    });
    final first = cubit.cache(DemoPdfKind.bast);
    await cubit.cache(DemoPdfKind.technicalFap);
    expect(repo.calls, 1);
    final pdf = DemoPdf(kind:DemoPdfKind.bast,number:selected.bast.number,
      revision:selected.bast.revision,bytes:Uint8List.fromList([1]));
    repo.gate.complete(Result.ok(pdf));
    await first;
    expect(cubit.state.cached[DemoPdfKind.bast], same(pdf));
    await cubit.cache(DemoPdfKind.bast);
    expect(repo.calls, 1);
    cubit.clear();
    expect(cubit.state.cached, isEmpty);
  });

  test('late cache result after close does not publish', () async {
    final selected = await detail(FakeDocumentRepository());
    final repo = ControlledRepository();
    final cubit = DemoPdfCubit(LoadDemoPdf(repo), selected);
    addTearDown(() async {
      if (!repo.gate.isCompleted) repo.gate.complete(const Result.error(CancelledFailure()));
      if (!cubit.isClosed) await cubit.close();
    });
    final pending = cubit.cache(DemoPdfKind.bast);
    await cubit.close();
    repo.gate.complete(const Result.error(NetworkFailure()));
    await pending;
    expect(cubit.state.cached, isEmpty);
    expect(cubit.state.failure, isNull);
  });

  test('viewer bounds page navigation and owns rendered state', () async {
    final pdf = DemoPdf(kind:DemoPdfKind.bast,number:'DEMO-BAST-001',
      revision:'demo-r1',bytes:Uint8List.fromList([1]));
    final cubit = DemoPdfViewerCubit(FixedRenderer(), pdf);
    addTearDown(cubit.close);
    await cubit.showPage(1);
    expect(cubit.state.image!.page, 1);
    await cubit.showPage(2);
    expect(cubit.state.image!.page, 2);
    await cubit.showPage(3);
    await cubit.showPage(0);
    expect(cubit.state.image!.page, 2);
  });
}
