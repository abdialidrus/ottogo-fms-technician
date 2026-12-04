import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ottogo_fms_technician/l10n/generated/app_localizations.dart';
import 'package:ottogo_fms_technician/l10n/locked_reason.dart';
import 'package:ottogo_fms_technician/presentation/app.dart';

void main() {
  test('generated locales include only ID and EN', () {
    expect(AppLocalizations.supportedLocales.map((l) => l.languageCode).toSet(), {'id','en'});
    expect(AppLocalizations.supportedLocales.first.languageCode, 'id');
  });

  for (final locale in [const Locale('id', 'ID'), const Locale('en', 'GB')]) {
    testWidgets('every locked reason localized for ${locale.languageCode}', (tester) async {
      tester.binding.platformDispatcher.localesTestValue = [locale];
      addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
      for (final reason in LockedReason.values) {
        await tester.pumpWidget(LockedApp(key: ValueKey(reason), reason: reason));
        await tester.pumpAndSettle();
        final context = tester.element(find.text('FMS Technician'));
        final strings = AppLocalizations.of(context);
        expect(Localizations.localeOf(context).languageCode, locale.languageCode);
        expect(find.text(lockedReasonMessage(strings, reason)), findsOneWidget);
        expect(find.byType(FilledButton), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('device language changes update safe shell without recreating router', (tester) async {
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.localesTestValue = const [Locale('ja'), Locale('en', 'GB'), Locale('id')];
    addTearDown(dispatcher.clearLocalesTestValue);
    await tester.pumpWidget(const LockedApp(reason: LockedReason.invalidConfig));
    await tester.pumpAndSettle();
    expect(find.text('The application configuration is invalid.'), findsOneWidget);
    final router = GoRouter.of(tester.element(find.text('FMS Technician')));
    dispatcher.localesTestValue = const [Locale('ja'), Locale('fr')];
    await tester.pumpAndSettle();
    expect(find.text('Konfigurasi aplikasi tidak valid.'), findsOneWidget);
    expect(GoRouter.of(tester.element(find.text('FMS Technician'))), same(router));
    expect(tester.takeException(), isNull);
  });

  testWidgets('unknown route is safe and localized in English', (tester) async {
    tester.binding.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    await tester.pumpWidget(const LockedApp());
    await tester.pumpAndSettle();
    GoRouter.of(tester.element(find.text('FMS Technician')))
      .go('/unknown/synthetic-private?token=synthetic-secret');
    await tester.pumpAndSettle();
    expect(find.text('This page is unavailable.'), findsOneWidget);
    expect(find.textContaining('synthetic-private'), findsNothing);
    expect(find.textContaining('synthetic-secret'), findsNothing);
    await tester.tap(find.text('Back to home'));
    await tester.pumpAndSettle();
    expect(find.text('Authentication integration is not available yet. Use demonstration mode with synthetic data only.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('caller-localized compatibility override is preserved', (tester) async {
    await tester.pumpWidget(const LockedApp(message: 'Synthetic custom message'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic custom message'), findsOneWidget);
  });
}
