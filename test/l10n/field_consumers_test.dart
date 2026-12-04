import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/sync_operation.dart';
import 'package:ottogo_fms_technician/domain/work_repository.dart';
import 'package:ottogo_fms_technician/domain/work_session.dart';
import 'package:ottogo_fms_technician/l10n/generated/app_localizations.dart';
import 'package:ottogo_fms_technician/l10n/generated/app_localizations_en.dart';
import 'package:ottogo_fms_technician/l10n/generated/app_localizations_id.dart';
import 'package:ottogo_fms_technician/presentation/activity_screen.dart';
import 'package:ottogo_fms_technician/presentation/sync_center.dart';

Widget host(Widget child, Locale locale) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

final date = DateTime.utc(2026, 12, 4, 15, 30);
final work = WorkSession(id: 'synthetic-w', kind: WorkKind.installation,
  createdAt: date, updatedAt: date, unit: 'DEMO-01',
  state: WorkState.completedLocally);
Future<void> noop(WorkSession session) async {}

void main() {
  test('all sync statuses retain distinct labels in both languages', () {
    for (final strings in [AppLocalizationsId(), AppLocalizationsEn()]) {
      expect(SyncStatus.values.map((s) => syncLabel(s, strings)).toSet(),
        hasLength(SyncStatus.values.length));
      expect(syncDescription(SyncStatus.confirmed, strings), strings.syncConfirmedDetail);
      expect(syncDescription(SyncStatus.unknownOutcome, strings), strings.syncUnknownOutcomeDetail);
    }
  });

  for (final locale in [const Locale('id'), const Locale('en')]) {
    testWidgets('activity preserves identifier and labels UTC: ${locale.languageCode}', (tester) async {
      await tester.pumpWidget(host(ActivityScreen(sessions: [work],
        busy: false, onOpen: noop), locale));
      await tester.pumpAndSettle();
      final strings = AppLocalizations.of(tester.element(find.byType(ActivityScreen)));
      await tester.scrollUntilVisible(find.textContaining('DEMO-01'), 100,
        scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('DEMO-01'), findsOneWidget);
      expect(find.textContaining('UTC'), findsOneWidget);
      expect(find.text(strings.completedSeeSync), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('English sync unknown outcome has no resend action and stale record disabled', (tester) async {
    await tester.pumpWidget(host(SyncCenter(operations: [
      PendingOperation(id: 'op', sessionId: work.id, createdAt: date,
        sync: const SyncSnapshot(status: SyncStatus.unknownOutcome, attempts: 1)),
    ], sessions: [work], onOpen: noop, busy: false, stale: true), const Locale('en')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('View work record'), 100,
      scrollable: find.byType(Scrollable).first);
    expect(find.text('Authoritative reconciliation required. Do not resend manually.'), findsOneWidget);
    final button = tester.widget<TextButton>(find.widgetWithText(TextButton, 'View work record'));
    expect(button.onPressed, isNull);
    expect(find.byType(FilledButton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty synchronization is localized without dispatch actions', (tester) async {
    await tester.pumpWidget(host(SyncCenter(operations: const [], sessions: const [],
      onOpen: noop, busy: false), const Locale('en')));
    await tester.pumpAndSettle();
    expect(find.text('No local operations yet.'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });
}
