import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/design_system/theme/app_theme.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/features/documents/data/fake_document_repository.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_models.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_usecases.dart';
import 'package:ottogo_fms_technician/features/documents/presentation/cubit/demo_handover_cubit.dart';
import 'package:ottogo_fms_technician/features/documents/presentation/demo_handover_page.dart';
import 'package:ottogo_fms_technician/l10n/generated/app_localizations.dart';

Future<void> openEditor(
  WidgetTester tester,
  BastDetail detail,
  Duration Function() elapsed, {
  Locale locale = const Locale('en'),
  double scale = 1,
  Size size = const Size(800, 1200),
  bool dark = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  addTearDown(() {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? AppTheme.dark : AppTheme.light,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
        ),
        child: child!,
      ),
      home: DemoHandoverPage(detail: detail, elapsedForTest: elapsed),
    ),
  );
  await tester.pumpAndSettle();
}

Future<BastDetail> fixture(FakeDocumentRepository repo) async =>
    (await GetBastDetail(repo)('DEMO-BAST-002') as Ok<BastDetail>).value;

Finder action(String label) => find.widgetWithText(FilledButton, label);

Future<void> reveal(WidgetTester tester, Finder finder) async {
  final scrollable = find.byType(Scrollable).first;
  if (finder.evaluate().isEmpty) {
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(position.minScrollExtent);
    await tester.pump();
    await tester.scrollUntilVisible(
      finder, 160, scrollable: scrollable, maxScrolls: 60,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pump();
}

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await reveal(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

DemoHandoverCubit editorCubit(WidgetTester tester) =>
    tester.element(find.byType(Scaffold).first).read<DemoHandoverCubit>();

AppLocalizations strings(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(Scaffold).first));

Future<void> completeSample(WidgetTester tester) async {
  final s = strings(tester);
  await tapVisible(tester, action(s.handoverCapture));
  final pad = find.byKey(const ValueKey('demo-stroke-pad'));
  final center = tester.getCenter(pad);
  final pointer = await tester.startGesture(center - const Offset(20, 10));
  await pointer.moveBy(const Offset(40, 20));
  await pointer.up();
  await tester.pump();
  await tester.tap(action(s.handoverSaveCapture));
  await tester.pumpAndSettle();
  await tapVisible(tester, find.widgetWithText(
    CheckboxListTile, s.handoverInstallCheck,
  ));
  await tapVisible(tester, find.widgetWithText(
    CheckboxListTile, s.handoverCheck,
  ));
  expect(editorCubit(tester).state.draft.blockers, isEmpty);
}

void main() {
  for (final (locale, size, dark) in [
    (const Locale('id'), const Size(768, 1024), false),
    (const Locale('en'), const Size(1024, 1366), true),
    (const Locale('en'), const Size(390, 844), false),
  ]) {
    testWidgets('portrait canvas labels and disabled save: ${locale.languageCode} $size',
        (tester) async {
      final semantics = tester.ensureSemantics();
      addTearDown(semantics.dispose);
      await openEditor(
        tester, await fixture(FakeDocumentRepository()),
        () => Duration.zero, locale: locale, size: size, dark: dark,
        scale: 1.5,
      );
      final s = strings(tester);
      await tapVisible(tester, action(s.handoverCapture));
      expect(find.bySemanticsLabel(s.handoverCanvasTitle), findsWidgets);
      expect(tester.widget<FilledButton>(action(s.handoverSaveCapture)).onPressed,
          isNull);
      await tester.tap(find.widgetWithText(TextButton, s.cancel));
      await tester.pumpAndSettle();
      expect(editorCubit(tester).state.draft.captures, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('capture is discarded after background and resume',
      (tester) async {
    await openEditor(tester, await fixture(FakeDocumentRepository()),
        () => Duration.zero);
    final s = strings(tester);
    await tapVisible(tester, action(s.handoverCapture));
    final pad = find.byKey(const ValueKey('demo-stroke-pad'));
    final center = tester.getCenter(pad);
    final gesture = await tester.startGesture(center - const Offset(20, 10));
    await gesture.moveBy(const Offset(40, 20));
    await gesture.up();
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await tester.tap(action(s.handoverSaveCapture));
    await tester.pumpAndSettle();
    expect(editorCubit(tester).state.draft.captures, isEmpty);
    expect(editorCubit(tester).state.intent, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('replacement detail disposes previous editor and starts fresh',
      (tester) async {
    final repo = FakeDocumentRepository();
    final first = await fixture(repo);
    final second = await fixture(repo);
    expect(identical(first, second), isFalse);
    final selected = ValueNotifier<BastDetail>(first);
    addTearDown(selected.dispose);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: ValueListenableBuilder<BastDetail>(
        valueListenable: selected,
        builder: (_, detail, _) => DemoHandoverPage(detail: detail),
      ),
    ));
    await tester.pumpAndSettle();
    final old = editorCubit(tester);
    old.acknowledge(installation: true, handover: false, note: true);
    await tester.pump();
    selected.value = second;
    await tester.pumpAndSettle();
    final current = editorCubit(tester);
    expect(old.isClosed, isTrue);
    expect(current, isNot(same(old)));
    expect(current.state.draft.detail, same(second));
    expect(current.state.draft.installation, isFalse);
    expect(current.state.draft.captures, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('covered route resets review before confirmation',
      (tester) async {
    var now = Duration.zero;
    await openEditor(tester, await fixture(FakeDocumentRepository()), () => now);
    final s = strings(tester);
    await completeSample(tester);
    await tapVisible(tester, action(s.handoverReview));
    final navigator = Navigator.of(tester.element(find.byType(Scaffold).first));
    final cover = navigator.push<void>(PageRouteBuilder<void>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => const Scaffold(body: Text('Cover')),
    ));
    await tester.pump();
    await tester.pump();
    navigator.pop();
    await tester.pumpAndSettle();
    await cover;
    now = const Duration(seconds: 20);
    await tester.pump(const Duration(milliseconds: 200));
    await reveal(tester, action(s.handoverReview));
    expect(editorCubit(tester).state.intent, isNull);
    await tapVisible(tester, action(s.handoverReview));
    await reveal(tester, action(s.handoverConfirm));
    expect(tester.widget<FilledButton>(action(s.handoverConfirm)).onPressed,
        isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('full sample flow requires 10 seconds and never changes BAST',
      (tester) async {
    final repo = FakeDocumentRepository();
    final detail = await fixture(repo);
    var now = Duration.zero;
    await openEditor(tester, detail, () => now);
    final s = strings(tester);
    await completeSample(tester);
    await tapVisible(tester, action(s.handoverReview));
    final confirm = action(s.handoverConfirm);
    await reveal(tester, confirm);
    now = const Duration(milliseconds: 9999);
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    now = const Duration(seconds: 10);
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    final state = editorCubit(tester).state;
    expect(state.intent, isNotNull);
    expect(state.draft.bast.status, BastStatus.draft);
    expect(state.draft.bast, same(detail.bast));
    expect((await fixture(repo)).bast.status, BastStatus.draft);
    expect(find.text(s.handoverIntentReady), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('backgrounding resets review and cancel requires a fresh wait',
      (tester) async {
    var now = Duration.zero;
    await openEditor(tester, await fixture(FakeDocumentRepository()), () => now);
    final s = strings(tester);
    await completeSample(tester);
    await tapVisible(tester, action(s.handoverReview));
    now = const Duration(seconds: 9);
    await tester.pump(const Duration(milliseconds: 200));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    now = const Duration(seconds: 20);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(editorCubit(tester).state.intent, isNull);
    await tapVisible(tester, action(s.handoverReview));
    await reveal(tester, action(s.handoverConfirm));
    expect(tester.widget<FilledButton>(action(s.handoverConfirm)).onPressed,
        isNull);
    await tapVisible(tester, find.widgetWithText(
      TextButton, s.handoverCancelReview,
    ));
    now = const Duration(seconds: 40);
    await tapVisible(tester, action(s.handoverReview));
    await reveal(tester, action(s.handoverConfirm));
    expect(tester.widget<FilledButton>(action(s.handoverConfirm)).onPressed,
        isNull);
    expect(editorCubit(tester).state.intent, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final locale in [const Locale('id'), const Locale('en')]) {
    testWidgets('320dp 2x dark editor shows blocked review: ${locale.languageCode}',
        (tester) async {
      await openEditor(
        tester,
        await fixture(FakeDocumentRepository()),
        () => Duration.zero,
        locale: locale,
        scale: 2,
        size: const Size(320, 800),
        dark: true,
      );
      final s = strings(tester);
      await reveal(tester, action(s.handoverReview));
      expect(tester.widget<FilledButton>(action(s.handoverReview)).onPressed,
          isNull);
      expect(editorCubit(tester).state.intent, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
