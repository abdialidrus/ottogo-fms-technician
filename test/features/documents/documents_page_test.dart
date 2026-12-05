import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/design_system/theme/app_theme.dart';
import 'package:ottogo_fms_technician/features/documents/data/fake_document_repository.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_models.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_usecases.dart';
import 'package:ottogo_fms_technician/features/documents/presentation/documents_page.dart';
import 'package:ottogo_fms_technician/l10n/generated/app_localizations.dart';

Widget host(FakeDocumentRepository repo, Locale locale, ThemeData theme, double scale,
  {bool enableDemoHandover = false}) =>
  MaterialApp(theme: theme, locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
    home: DocumentsPage(list: ListBast(repo), detail: GetBastDetail(repo),
      enableDemoHandover: enableDemoHandover));

void main() {
  for (final (id, enabled, expected) in [
    ('DEMO-BAST-001', false, false),
    ('DEMO-BAST-001', true, true),
    ('DEMO-BAST-005', true, false),
    ('DEMO-BAST-006', true, false),
    ('DEMO-BAST-007', true, false),
  ]) {
    testWidgets('handover admission $id flag=$enabled', (tester) async {
      await tester.pumpWidget(host(
        FakeDocumentRepository(), const Locale('en'), AppTheme.light, 1,
        enableDemoHandover: enabled,
      ));
      await tester.pumpAndSettle();
      if (id == 'DEMO-BAST-006' || id == 'DEMO-BAST-007') {
        final category = id == 'DEMO-BAST-006'
            ? BastCategory.completed : BastCategory.review;
        await tester.tap(find.byKey(ValueKey(category)));
        await tester.pumpAndSettle();
      }
      final row = find.byKey(ValueKey(id));
      await tester.scrollUntilVisible(row, 160,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(row);
      await tester.pumpAndSettle();
      final s = AppLocalizations.of(tester.element(find.byType(Scaffold).first));
      final open = find.widgetWithText(FilledButton, s.handoverOpen);
      if (expected) {
        await tester.scrollUntilVisible(open, 160,
            scrollable: find.byType(Scrollable).first);
        expect(open, findsOneWidget);
      } else {
        final scrollable = find.byType(Scrollable).first;
        final position = tester.state<ScrollableState>(scrollable).position;
        for (var i = 0; i < 60; i++) {
          expect(open, findsNothing);
          if (position.extentAfter <= 0) break;
          await tester.drag(scrollable, const Offset(0, -160));
          await tester.pumpAndSettle();
        }
        expect(position.extentAfter, lessThanOrEqualTo(1));
        expect(open, findsNothing);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final locale in [const Locale('id'), const Locale('en')]) {
    testWidgets('narrow 2x localized list and detail: ${locale.languageCode}', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(host(FakeDocumentRepository(), locale, AppTheme.dark, 2));
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('DEMO-BAST-001'));
      await tester.scrollUntilVisible(row, 180,
        scrollable: find.byType(Scrollable).first);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('DEMO-BAST-001'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('review filter exposes partial FINAL rather than completed', (tester) async {
    await tester.pumpWidget(host(FakeDocumentRepository(), const Locale('en'), AppTheme.light, 1));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey(BastCategory.review)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('DEMO-BAST-007')), findsOneWidget);
    expect(find.byKey(const ValueKey('DEMO-BAST-006')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('DEMO-BAST-007')));
    await tester.pumpAndSettle();
    expect(find.text('DEMO-BAST-007'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed read exposes retry and no fixture records', (tester) async {
    await tester.pumpWidget(host(FakeDocumentRepository(simulateReadFailure:true),
      const Locale('en'), AppTheme.light, 1));
    await tester.pumpAndSettle();
    expect(find.text('Sample documents could not be loaded'), findsOneWidget);
    expect(find.byKey(const ValueKey('DEMO-BAST-001')), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
  });
}
