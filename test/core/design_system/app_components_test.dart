import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/design_system/components/app_action_button.dart';
import 'package:ottogo_fms_technician/core/design_system/components/app_confirmation_dialog.dart';
import 'package:ottogo_fms_technician/core/design_system/components/app_empty_state.dart';
import 'package:ottogo_fms_technician/core/design_system/components/app_error_state.dart';
import 'package:ottogo_fms_technician/core/design_system/components/app_loading_state.dart';
import 'package:ottogo_fms_technician/core/design_system/components/app_message.dart';
import 'package:ottogo_fms_technician/core/design_system/components/app_section_header.dart';
import 'package:ottogo_fms_technician/core/design_system/components/app_status_badge.dart';
import 'package:ottogo_fms_technician/core/design_system/theme/app_semantic_colors.dart';
import 'package:ottogo_fms_technician/core/design_system/theme/app_theme.dart';

Widget host(Widget child, {ThemeData? theme, double width = 320, double scale = 1}) =>
    MaterialApp(theme: theme ?? AppTheme.light,
      home: Scaffold(body: Builder(builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: Align(alignment: Alignment.topCenter, child: SizedBox(
          width: width, child: SingleChildScrollView(child: child),
        )),
      ))));

void main() {
  testWidgets('enabled action callback and minimum touch target', (tester) async {
    var calls = 0;
    await tester.pumpWidget(host(AppActionButton(label: 'Save',
      loadingLabel: 'Saving', icon: Icons.save, onPressed: () => calls++)));
    final button = find.byType(FilledButton);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    await tester.tap(button);
    expect(calls, 1);
  });

  testWidgets('loading disables native button and exposes caller label', (tester) async {
    var calls = 0;
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);
    await tester.pumpWidget(host(AppActionButton(label: 'Save',
      loadingLabel: 'Saving', loading: true, onPressed: () => calls++)));
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(find.bySemanticsLabel('Saving'), findsWidgets);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    expect(calls, 0);
  });

  testWidgets('null action remains disabled without progress', (tester) async {
    await tester.pumpWidget(host(const AppActionButton(label: 'Save',
      loadingLabel: 'Saving', onPressed: null)));
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  for (final theme in [AppTheme.light, AppTheme.dark]) {
    testWidgets('long labels at 320dp and 2x: ${theme.brightness}', (tester) async {
      await tester.pumpWidget(host(
        const Column(children: [
          AppMessage(message: 'Informasi panjang untuk teknisi yang perlu diperiksa kembali.',
            tone: AppTone.info, icon: Icons.info_outline),
          AppStatusBadge(label: 'Memerlukan peninjauan kembali sebelum dilanjutkan',
            tone: AppTone.warning, icon: Icons.warning_amber),
          AppActionButton(label: 'Simpan hasil pengukuran secara lokal',
            loadingLabel: 'Menyimpan', onPressed: null),
          AppEmptyState(title: 'Belum ada catatan', message: 'Tambahkan catatan baru.',
            icon: Icons.inbox_outlined),
          AppErrorState(title: 'Data belum tersedia', message: 'Periksa data kembali.'),
        ]), theme: theme, scale: 2));
      expect(tester.takeException(), isNull);
      expect(find.byType(AppStatusBadge), findsOneWidget);
    });
  }

  testWidgets('semantic labels and caller-selected colors are retained', (tester) async {
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);
    await tester.pumpWidget(host(const Column(children: [
      AppMessage(message: 'Review required', tone: AppTone.warning,
        icon: Icons.warning_amber, announce: true),
      AppStatusBadge(label: 'Local only', tone: AppTone.info, icon: Icons.lock_outline),
    ])));
    expect(find.bySemanticsLabel('Review required'), findsOneWidget);
    expect(find.bySemanticsLabel('Local only'), findsOneWidget);
    final text = tester.widget<Text>(find.text('Local only'));
    expect(text.style?.color, AppSemanticColors.light.info.foreground);
  });

  testWidgets('loading state has accessible label without duplicate visible label', (tester) async {
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);
    await tester.pumpWidget(host(const AppLoadingState(label: 'Loading local data')));
    expect(find.bySemanticsLabel('Loading local data'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('empty action and error retry are optional and caller-owned', (tester) async {
    var actions = 0;
    var retries = 0;
    await tester.pumpWidget(host(Column(children: [
      AppEmptyState(title: 'Empty', message: 'No data', icon: Icons.inbox,
        actionLabel: 'Add', onAction: () => actions++),
      AppErrorState(title: 'Failed', message: 'Safe error', retryLabel: 'Retry',
        onRetry: () => retries++),
    ])));
    await tester.tap(find.text('Add'));
    await tester.ensureVisible(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    expect(actions, 1);
    expect(retries, 1);
    await tester.pumpWidget(host(const AppErrorState(title: 'Failed', message: 'Safe error')));
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('header stacks under narrow parent even on wide screen', (tester) async {
    const header = AppSectionHeader(title: 'Inventory', supportingText: 'Local data',
      trailing: Text('Action'));
    await tester.pumpWidget(host(header, width: 399));
    expect(tester.getTopLeft(find.text('Action')).dy,
      greaterThan(tester.getBottomLeft(find.text('Inventory')).dy));
    await tester.pumpWidget(host(header, width: 500));
    expect(tester.getTopLeft(find.text('Action')).dy,
      lessThan(tester.getBottomLeft(find.text('Inventory')).dy));
    await tester.pumpWidget(host(header, width: 500, scale: 1.5));
    expect(tester.getTopLeft(find.text('Action')).dy,
      greaterThan(tester.getBottomLeft(find.text('Inventory')).dy));
    expect(tester.takeException(), isNull);
  });

  for (final dismissal in ['confirm', 'cancel', 'back', 'barrier']) {
    testWidgets('confirmation returns true only for explicit confirm: $dismissal', (tester) async {
      bool? answer;
      await tester.pumpWidget(host(Builder(builder: (context) => TextButton(
        onPressed: () async {
          answer = await showAppConfirmationDialog(context: context,
            title: 'Confirm', message: 'Review the action first.',
            cancelLabel: 'Cancel', confirmLabel: 'Continue', destructive: true);
        },
        child: const Text('Open'),
      ))));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      switch (dismissal) {
        case 'confirm': await tester.tap(find.text('Continue'));
        case 'cancel': await tester.tap(find.text('Cancel'));
        case 'back': await tester.binding.handlePopRoute();
        case 'barrier': await tester.tapAt(const Offset(5, 5));
      }
      await tester.pumpAndSettle();
      expect(answer, dismissal == 'confirm');
      expect(find.byType(AlertDialog), findsNothing);
    });
  }

  testWidgets('dialog fits 320dp and 2x text with long labels', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.dark,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
        child: child!,
      ),
      home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () async {
          await showAppConfirmationDialog(context: context,
            title: 'Konfirmasi perubahan pencatatan',
            message: 'Pastikan hasil pengukuran telah diperiksa sebelum melanjutkan pencatatan.',
            cancelLabel: 'Batalkan tindakan', confirmLabel: 'Lanjutkan tindakan');
        },
        child: const Text('Open'),
      )))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(AlertDialog), findsOneWidget);
  });
}
