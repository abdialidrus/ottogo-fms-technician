import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/features/documents/data/fake_document_repository.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_models.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_usecases.dart';
import 'package:ottogo_fms_technician/features/documents/domain/demo_pdf.dart';
import 'package:ottogo_fms_technician/features/documents/presentation/demo_pdf_panel.dart';
import 'package:ottogo_fms_technician/l10n/generated/app_localizations.dart';

class FixturePdfRepository implements DemoPdfRepository {
  @override
  Future<Result<DemoPdf>> load(DemoPdfRequest request) async =>
    Result.ok(DemoPdf(kind:request.kind,number:request.detail.bast.number,
      revision:request.detail.bast.revision,bytes:Uint8List.fromList([1])));
}

class FixtureRenderer implements DemoPdfRenderer {
  @override
  Future<Result<DemoPdfPageImage>> render(DemoPdf pdf,int page) async =>
    Result.ok(DemoPdfPageImage(page:page,totalPages:2,bytes:base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jR2sAAAAASUVORK5CYII=')));
}

Future<BastDetail> restrictedDetail() async =>
  (await GetBastDetail(FakeDocumentRepository())('DEMO-BAST-005') as Ok<BastDetail>).value;

Widget host(BastDetail detail) => MaterialApp(
  locale:const Locale('en'),
  localizationsDelegates:AppLocalizations.localizationsDelegates,
  supportedLocales:AppLocalizations.supportedLocales,
  home:Scaffold(body:ListView(children:[
    DemoPdfPanel(detail:detail,load:LoadDemoPdf(FixturePdfRepository()),renderer:FixtureRenderer()),
  ])));

void main() {
  testWidgets('missing FAP hides its PDF and simulated export explicitly confirms', (tester) async {
    final detail = await restrictedDetail();
    await tester.pumpWidget(host(detail));
    await tester.pumpAndSettle();
    expect(find.text('Sample technical FAP PDF'), findsNothing);
    await tester.tap(find.text('Save sample in memory'));
    await tester.pumpAndSettle();
    expect(find.text('View sample PDF'), findsOneWidget);
    await tester.tap(find.text('Simulate export'));
    await tester.pumpAndSettle();
    expect(find.text('This is a simulation only. No file is written or shared outside the app.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Export simulation complete. No file was created.'), findsNothing);
    await tester.tap(find.text('Simulate export'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton,'Simulate export'));
    await tester.pumpAndSettle();
    expect(find.text('Export simulation complete. No file was created.'), findsOneWidget);
  });

  testWidgets('viewer page navigation and explicit clear', (tester) async {
    final detail = await restrictedDetail();
    await tester.pumpWidget(host(detail));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save sample in memory'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View sample PDF'));
    await tester.pumpAndSettle();
    expect(find.text('Page 1 of 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('Page 2 of 2'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear sample cache'));
    await tester.pumpAndSettle();
    expect(find.text('View sample PDF'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
